import Foundation

@objc final class SAAutoIncrementRuleSupport: NSObject {
    private static let autoIncrementExtraValue = "AUTO_INCREMENT"
    private static let sqlite84RestrictedExtraValues: Set<String> = [
        "AUTO_INCREMENT",
        "SERIAL DEFAULT VALUE"
    ]

    private static let integerFieldTypes: Set<String> = [
        "TINYINT",
        "SMALLINT",
        "MEDIUMINT",
        "INT",
        "INTEGER",
        "BIGINT",
        "BOOL",
        "BOOLEAN"
    ]

    @objc static func isAutoIncrementExtraValue(_ value: Any?) -> Bool {
        guard let value = value as? String else { return false }

        return normalizedExtraValue(value) == autoIncrementExtraValue
    }

    @objc(isSQLite84AutoIncrementRuleExtraValue:)
    static func isSQLite84AutoIncrementRuleExtraValue(_ value: Any?) -> Bool {
        guard let value = value as? String else { return false }

        return sqlite84RestrictedExtraValues.contains(normalizedExtraValue(value))
    }

    @objc static func fieldTypeAllowsAutoIncrement(_ fieldType: String?) -> Bool {
        return integerFieldTypes.contains(normalizedFieldType(fieldType))
    }

    @objc(resetSQLForTable:inDatabase:nextValue:)
    static func resetSQL(forTable table: String, inDatabase schema: String, nextValue: NSNumber) -> String? {
        guard let nextID = Int64(exactly: nextValue), nextID > 0 else { return nil }

        let sequence = "\"" + schema.replacingOccurrences(of: "\"", with: "\"\"") + "\".sqlite_sequence"
        let name = "'" + table.replacingOccurrences(of: "'", with: "''") + "'"
        // name isn't unique. Reuse the existing rowid or let SQLite allocate one
        // when the table has never been written to. seq stores the last ID used.
        return """
            INSERT INTO \(sequence) (rowid, name, seq)
            VALUES ((SELECT rowid FROM \(sequence) WHERE name = \(name)), \(name), \(nextID - 1))
            ON CONFLICT(rowid) DO UPDATE SET seq = excluded.seq
            """
    }

    private static func normalizedExtraValue(_ value: String) -> String {
        return value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func normalizedFieldType(_ fieldType: String?) -> String {
        guard var type = fieldType?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !type.isEmpty else {
            return ""
        }

        if let lengthStart = type.firstIndex(of: "(") {
            type = String(type[..<lengthStart])
        }

        return type.components(separatedBy: .whitespacesAndNewlines).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
