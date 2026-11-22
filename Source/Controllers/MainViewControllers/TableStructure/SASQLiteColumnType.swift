import Foundation

@objc final class SASQLiteColumnType: NSObject {
    @objc static func suggestions(strict: Bool) -> [String] {
        strict ? ["INTEGER", "INT", "REAL", "TEXT", "BLOB", "ANY"]
               : ["INTEGER", "REAL", "TEXT", "BLOB", "NUMERIC"]
    }

    // SQLite tests these substrings in this order, including INT in POINT.
    @objc static func group(for declaration: String, strict: Bool) -> String {
        let type = declaration.uppercased()
        if strict && type == "ANY" { return "any" }
        if type.contains("INT") { return "integer" }
        if ["CHAR", "CLOB", "TEXT"].contains(where: type.contains) { return "textdata" }
        if type.isEmpty || type.contains("BLOB") { return "blobdata" }
        if ["REAL", "FLOA", "DOUB"].contains(where: type.contains) { return "float" }
        return "numeric"
    }

    @objc static func help(for type: String) -> String? {
        switch type {
        case "INT", "INTEGER":
            return NSLocalizedString("Integer affinity. Only INTEGER PRIMARY KEY can alias the rowid.", comment: "SQLite integer column type help")
        case "TEXT":
            return NSLocalizedString("Text affinity. Numeric values are converted to text.", comment: "SQLite text column type help")
        case "REAL":
            return NSLocalizedString("Real affinity. Numeric values are read as floating-point numbers.", comment: "SQLite real column type help")
        case "BLOB":
            return NSLocalizedString("Blob affinity. Values retain their storage class. A STRICT BLOB column accepts binary data.", comment: "SQLite blob column type help")
        case "NUMERIC":
            return NSLocalizedString("Numeric affinity. Numeric text is converted to an integer or a real number when possible.", comment: "SQLite numeric column type help")
        case "ANY":
            return NSLocalizedString("In a STRICT table, ANY preserves each value and its storage class.", comment: "SQLite strict ANY column type help")
        default:
            return nil
        }
    }

    @objc static func definition(for row: [String: Any], nullDisplay: String) -> String {
        func identifier(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }

        let type = (row["type"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let length = (row["length"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = [identifier(row["name"] as? String ?? "")]
        if !type.isEmpty {
            parts.append(identifier(length.isEmpty ? type : "\(type)(\(length))"))
        }
        if let collation = row["collation"] as? String {
            parts.append("COLLATE " + identifier(collation))
        }
        let nullable = (row["null"] as? NSNumber)?.boolValue ?? (row["null"] as? NSString)?.boolValue ?? true
        if !nullable { parts.append("NOT NULL") }
        if let value = row["default"] as? String, !value.isEmpty {
            if value == row["defaultSQL"] as? String {
                parts.append("DEFAULT " + value)
            } else if value == nullDisplay {
                if nullable { parts.append("DEFAULT NULL") }
            } else if group(for: type, strict: false) == "textdata",
                      !value.hasPrefix("'"), !value.hasPrefix("\""), !value.hasPrefix("(") {
                parts.append("DEFAULT '" + value.replacingOccurrences(of: "'", with: "''") + "'")
            } else {
                parts.append("DEFAULT " + value)
            }
        }
        let remaining = (row["unparsed"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let storage = row["generatedalways"] as? String {
            parts.append("GENERATED ALWAYS AS " + remaining + " " + storage)
        } else if let keyword = remaining.split(whereSeparator: { $0.isWhitespace || $0 == "(" }).first,
                  ["CHECK", "REFERENCES", "CONSTRAINT", "UNIQUE"].contains(keyword.uppercased()) {
            parts.append(remaining)
        }
        return parts.joined(separator: " ")
    }

    @objc static func isBlankName(_ name: String?) -> Bool {
        (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // Keep the legacy consumers' base type and length fields alongside SQLite's full declaration.
    @objc static func columns(from rows: [[Any]], parsed: [[String: Any]]) -> [[String: Any]] {
        var detailsByName: [String: [String: Any]] = [:]
        for column in parsed {
            if let name = column["name"] as? String { detailsByName[name] = column }
        }
        return rows.enumerated().map { index, row in
            let name = row[1] as! String
            let declaration = row[2] as? String ?? ""
            let strict = (row[7] as? NSNumber)?.boolValue == true
            var column = detailsByName[name] ?? [:]
            column["name"] = name
            column["datacolumnindex"] = String(index)
            column["declaredType"] = declaration
            column["strict"] = strict
            column["typegrouping"] = group(for: declaration, strict: strict)
            column["type"] = declaration
            column.removeValue(forKey: "decimals")
            column.removeValue(forKey: "length")
            if declaration.hasSuffix(")"), let opening = declaration.lastIndex(of: "(") {
                column["type"] = declaration[..<opening].trimmingCharacters(in: .whitespaces)
                column["length"] = String(declaration[declaration.index(after: opening)..<declaration.index(before: declaration.endIndex)])
            }
            column["null"] = (row[3] as? NSNumber)?.boolValue == false
            column["defaultSQL"] = row[4] as? String
            if column["default"] == nil { column["default"] = row[4] as? String }
            column["pkPosition"] = row[5]
            column["isprimarykey"] = (row[5] as? Int ?? 0) > 0 ? true : nil
            column["rowidAlias"] = row[8]
            switch (row[6] as? NSNumber)?.intValue {
            case 2: column["generatedalways"] = "VIRTUAL"
            case 3: column["generatedalways"] = "STORED"
            default: break
            }
            return column
        }
    }

    @objc static func primaryKey(in columns: [[String: Any]]) -> [String] {
        columns.filter { ($0["pkPosition"] as? Int ?? 0) > 0 }
            .sorted { ($0["pkPosition"] as? Int ?? 0) < ($1["pkPosition"] as? Int ?? 0) }
            .compactMap { $0["name"] as? String }
    }

    @objc static func indexLabel(primary: Bool, indexes: [[String: Any]], column: String) -> String {
        if primary { return "PRI" }
        var label = ""
        for index in indexes where index["Column_name"] as? String == column {
            if (index["Non_unique"] as? NSString)?.integerValue == 0 { return "UNI" }
            label = "MUL"
        }
        return label
    }
}
