import XCTest

final class SASQLiteColumnTypeTests: XCTestCase {
    func testMenusAndAffinityPrecedence() {
        XCTAssertEqual(SASQLiteColumnType.suggestions(strict: true), ["INTEGER", "INT", "REAL", "TEXT", "BLOB", "ANY"])
        XCTAssertEqual(SASQLiteColumnType.suggestions(strict: false), ["INTEGER", "REAL", "TEXT", "BLOB", "NUMERIC"])
        for (type, group) in [("FLOATING POINT", "integer"), ("CHARBLOB", "textdata"), ("", "blobdata"),
                              ("DOUBLE PRECISION", "float"), ("BOOLEAN", "numeric"), ("ANY", "numeric")] {
            XCTAssertEqual(SASQLiteColumnType.group(for: type, strict: false), group)
        }
        XCTAssertEqual(SASQLiteColumnType.group(for: "ANY", strict: true), "any")
    }

    func testColumnDraftNameAndIndexPriority() {
        XCTAssertTrue(SASQLiteColumnType.isBlankName(""))
        XCTAssertTrue(SASQLiteColumnType.isBlankName(" \t"))
        XCTAssertFalse(SASQLiteColumnType.isBlankName("book title"))
        let indexes = [["Column_name": "id", "Non_unique": "1"], ["Column_name": "id", "Non_unique": "0"]]
        XCTAssertEqual(SASQLiteColumnType.indexLabel(primary: true, indexes: indexes, column: "id"), "PRI")
        XCTAssertEqual(SASQLiteColumnType.indexLabel(primary: false, indexes: indexes, column: "id"), "UNI")
    }
}
