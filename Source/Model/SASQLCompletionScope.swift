import Foundation

/// Resolves SQL qualifiers against one document's cached databases and tables.
@objc final class SASQLCompletionScope: NSObject {
    @objc private(set) var databaseKey: String?
    @objc private(set) var tableKey: String?

    @objc(initWithStructure:connectionID:currentDatabaseKey:database:table:delimiter:)
    init(structure: NSDictionary, connectionID: String, currentDatabaseKey: String?,
         database: String?, table: String?, delimiter: String) {
        super.init()

        if let database, !database.isEmpty {
            let key = connectionID + delimiter + database
            guard let entry = structure[key] else { return }
            databaseKey = key
            if let table, let tables = entry as? NSDictionary {
                let candidate = key + delimiter + table
                if tables[candidate] != nil { tableKey = candidate }
            }
            return
        }

        // A single qualifier can name a schema or a table. Only narrow the
        // suggestions when the name is unambiguous, preserving its spelling.
        guard let table, !table.isEmpty else { return }
        var match: (database: String, table: String?)?
        let databaseCandidate = connectionID + delimiter + table
        for case let key as String in structure.allKeys {
            if key.caseInsensitiveCompare(databaseCandidate) == .orderedSame {
                guard match == nil else { return }
                match = (key, nil)
            }
            guard let tables = structure[key] as? NSDictionary else { continue }
            let candidate = key + delimiter + table
            for case let name as String in tables.allKeys where name.caseInsensitiveCompare(candidate) == .orderedSame {
                guard match == nil else { return }
                match = (key, name)
            }
        }
        guard let match, match.table == nil || match.database == currentDatabaseKey else { return }
        databaseKey = match.database
        tableKey = match.table
    }

    /// Keep only the column names and type labels used in the completion list.
    @objc(tableWithMetadata:key:type:delimiter:)
    static func table(metadata: [[Any]], key: String, type: NSNumber, delimiter: String) -> [String: Any] {
        var table: [String: Any] = ["  struct_type  ": type]
        // columnMetadataForTable returns cid, name, type, notnull, default, pk, …
        for row in metadata {
            guard row.count >= 6, let name = row[1] as? String else { continue }
            let declaredType = row[2] as? String ?? ""
            let primary = (row[5] as? NSNumber)?.intValue ?? 0
            table[key + delimiter + name] = primary > 0 ? declaredType + " PRI" : declaredType
        }
        return table
    }
}
