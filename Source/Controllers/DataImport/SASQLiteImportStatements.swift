import Foundation
import SQLite3

/// The legacy tokenizer finds unquoted semicolons. SQLite decides whether
/// they end the statement or separate steps inside a trigger body.
@objc final class SASQLiteImportStatements: NSObject {
    private var pending = ""
    private var first = true
    @objc private(set) var isRowPenDump = false

    @objc(consumeFragment:)
    func consume(_ fragment: String) -> String? {
        if first {
            isRowPenDump = fragment.drop(while: { $0 == "\u{feff}" || $0.isWhitespace }).hasPrefix("-- RowPen SQLite dump\n")
            first = false
        }
        guard isRowPenDump else { return fragment }
        pending += fragment + ";"
        guard sqlite3_complete(pending) != 0 else { return nil }
        defer { pending.removeAll(keepingCapacity: false) }
        return pending
    }

    @objc(remainderWithTail:)
    func remainder(with tail: String) -> String { pending + tail }
}
