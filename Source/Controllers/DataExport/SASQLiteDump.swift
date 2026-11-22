import Foundation

@objc final class SASQLiteDump: NSObject {
    private let operation: SPSQLExporter
    private let sqliteConnection: SADatabaseConnection
    private let schema: String
    private var dependentDefinitions: [String] = []

    private init(_ operation: SPSQLExporter) {
        self.operation = operation
        sqliteConnection = operation.connection
        schema = operation.sqlDatabaseName
    }

    @objc(exportOperation:)
    static func run(_ operation: SPSQLExporter) {
        let dump = SASQLiteDump(operation)
        operation.exportProcessIsRunning = true
        dump.notify(#selector(SPSQLExporterProtocol.sqlExportProcessWillBegin(_:)))
        do {
            var outcome: Result<Void, Error>?
            try dump.sqliteConnection.withReadSnapshot {
                outcome = Result { try dump.writeObjects() }
            }
            try outcome?.get()
            try dump.write("COMMIT;\nPRAGMA foreign_keys=ON;\n")
        } catch {
            if !operation.isCancelled {
                operation.sqlExportErrors = error.localizedDescription
                let comment = error.localizedDescription.components(separatedBy: .newlines).map { "-- " + $0 }.joined(separator: "\n")
                operation.write("ROLLBACK;\nPRAGMA foreign_keys=ON;\n")
                if operation.sqlOutputIncludeErrors { operation.write(comment + "\n") }
            }
        }
        operation.exportOutputFile.close()
        operation.exportProcessIsRunning = false
        if let error = operation.exportOutputFile.fileHandleError { operation.sqlExportErrors = error }
        if !operation.isCancelled { dump.notify(#selector(SPSQLExporterProtocol.sqlExportProcessComplete(_:))) }
    }

    private func notify(_ selector: Selector) {
        DispatchQueue.main.async { [operation] in
            _ = operation.delegate?.perform(selector, with: operation)
        }
    }

    private func write(_ sql: String) throws {
        if operation.isCancelled { throw CancellationError() }
        operation.write(sql)
        if let error = operation.exportOutputFile.fileHandleError {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [NSLocalizedDescriptionKey: error])
        }
    }

    private func writeObjects() throws {
        let encoding = try sqliteConnection.rows(forSQL: "PRAGMA \(identifier(schema)).encoding").first?.first as? String ?? "UTF-8"
        try write((operation.sqlOutputIncludeUTF8BOM ? "\u{feff}" : "") + "-- RowPen SQLite dump\nPRAGMA encoding=\(literal(encoding));\nPRAGMA foreign_keys=OFF;\nBEGIN TRANSACTION;\n")
        for case let item as [Any] in operation.sqlExportTables {
            guard item.count >= 4, let name = item[0] as? String else { throw CocoaError(.fileReadCorruptFile) }
            let structure = (item[1] as? NSNumber)?.boolValue == true
            let content = (item[2] as? NSNumber)?.boolValue == true
            let drop = (item[3] as? NSNumber)?.boolValue == true
            guard structure || content || drop else { continue }
            operation.sqlExportCurrentTable = name
            operation.sqlCurrentTableExportIndex += 1
            notify(#selector(SPSQLExporterProtocol.sqlExportProcessWillBeginFetchingData(_:)))
            let catalog = "\(identifier(schema)).sqlite_schema"
            let metadata = try sqliteConnection.rows(forSQL: "SELECT type, wr FROM pragma_table_list WHERE schema=\(literal(schema)) AND name=\(literal(name))")
            guard let row = metadata.first, let type = row[0] as? String, ["view", "table"].contains(type) else {
                let format = NSLocalizedString("Cannot export “%@” as an ordinary SQLite table or view.", comment: "SQL dump of missing, virtual or shadow table")
                throw NSError(domain: "RowPen.Export", code: 1, userInfo: [NSLocalizedDescriptionKey: String(format: format, name)])
            }
            let definitions = try sqliteConnection.rows(forSQL: "SELECT type, sql FROM \(catalog) WHERE tbl_name=\(literal(name)) AND sql IS NOT NULL ORDER BY rowid")
            if drop { try write("DROP \(type.uppercased()) IF EXISTS \(identifier(name));\n") }
            if structure {
                for definition in definitions {
                    guard let kind = definition[0] as? String, let sql = definition[1] as? String else { throw CocoaError(.fileReadCorruptFile) }
                    // A newline terminates any trailing SQL line comment in the stored definition.
                    if kind == "table" { try write(sql + "\n;\n") }
                    else { dependentDefinitions.append(sql + "\n;\n") }
                }
            }
            if type == "table" && content {
                try writeRows(name, withoutRowID: (row[1] as? NSNumber)?.boolValue == true)
            }
            if type == "table" && structure && operation.sqlOutputIncludeAutoIncrement {
                let exists = try sqliteConnection.rows(forSQL: "SELECT 1 FROM \(catalog) WHERE name='sqlite_sequence'")
                if !exists.isEmpty {
                    let sequence = try sqliteConnection.rows(forSQL: "SELECT quote(seq) FROM \(identifier(schema)).sqlite_sequence WHERE name=\(literal(name))")
                    if let value = sequence.first?.first as? String {
                        try write("DELETE FROM sqlite_sequence WHERE name=\(literal(name));\nINSERT INTO sqlite_sequence(name,seq) VALUES(\(literal(name)),\(value));\n")
                    }
                }
            }
        }
        for definition in dependentDefinitions { try write(definition) }
    }

    private func writeRows(_ name: String, withoutRowID: Bool) throws {
        let info = try sqliteConnection.rows(forSQL: "PRAGMA \(identifier(schema)).table_xinfo(\(literal(name)))")
        var columns = info.compactMap { row -> String? in
            guard (row[6] as? NSNumber)?.intValue == 0 else { return nil }
            return row[1] as? String
        }
        if !withoutRowID {
            let names = info.compactMap { ($0[1] as? String)?.lowercased() }
            if let alias = ["rowid", "_rowid_", "oid"].first(where: { !names.contains($0) }) { columns.insert(alias, at: 0) }
        }
        let expressions = columns.map { name in
            let c = identifier(name)
            // quote() truncates text at NUL. Preserve its encoded bytes, and use a round-tripping decimal for REAL.
            return "CASE WHEN typeof(\(c))='text' AND instr(\(c),char(0))>0 THEN 'CAST(X'''||hex(\(c))||''' AS TEXT)' WHEN typeof(\(c))='real' THEN CASE WHEN abs(\(c))>1.7976931348623157e308 THEN CASE WHEN \(c)>0 THEN '1e999' ELSE '-1e999' END ELSE printf('%!.17g',\(c)) END ELSE quote(\(c)) END"
        }
        let rows = try sqliteConnection.rows(forSQL: "SELECT \(expressions.joined(separator: ",")) FROM \(identifier(schema)).\(identifier(name))")
        let prefix = "INSERT INTO \(identifier(name)) (\(columns.map(identifier).joined(separator: ","))) VALUES\n"
        let byRows = operation.sqlInsertDivider.rawValue == 1
        let limit = max(1, operation.sqlInsertAfterNValue)
        var count = 0, bytes = 0, lastProgress = -1
        notify(#selector(SPSQLExporterProtocol.sqlExportProcessWillBeginWritingData(_:)))
        for (offset, row) in rows.enumerated() {
            guard let fields = row as? [String] else { throw CocoaError(.fileReadCorruptFile) }
            let values = "(" + fields.joined(separator: ",") + ")"
            if count > 0 && (byRows ? count >= limit : bytes / 1024 >= limit) {
                try write(";\n")
                count = 0
                bytes = 0
            }
            try write((count == 0 ? prefix : ",\n") + values)
            count += 1
            bytes += values.utf8.count + 2
            let progress = Int(Double(offset + 1) / Double(rows.count) * operation.exportMaxProgress)
            if progress != lastProgress {
                operation.exportProgressValue = Double(progress)
                notify(#selector(SPSQLExporterProtocol.sqlExportProcessProgressUpdated(_:)))
                lastProgress = progress
            }
        }
        if count > 0 { try write(";\n") }
    }

    private func identifier(_ name: String) -> String { "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    private func literal(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "''") + "'" }
}
