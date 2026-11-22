import XCTest

final class SASQLiteImportStatementsTests: XCTestCase {
    func testTriggerIsOneStatementAcrossFragments() {
        let reader = SASQLiteImportStatements()
        XCTAssertNotNil(reader.consume("\u{feff}-- RowPen SQLite dump\nBEGIN"))
        XCTAssertNil(reader.consume("CREATE TRIGGER tr AFTER INSERT ON t BEGIN SELECT 'x;y'"))
        XCTAssertNil(reader.consume(" SELECT 2"))
        XCTAssertEqual(reader.consume(" END"), "CREATE TRIGGER tr AFTER INSERT ON t BEGIN SELECT 'x;y'; SELECT 2; END;")
        XCTAssertEqual(reader.consume("COMMIT"), "COMMIT;")
    }

    func testOrdinaryScriptRetainsOriginalFragments() {
        let reader = SASQLiteImportStatements()
        XCTAssertEqual(reader.consume("SELECT 1"), "SELECT 1")
        XCTAssertFalse(reader.isRowPenDump)
        XCTAssertEqual(reader.remainder(with: "SELECT 2"), "SELECT 2")
    }
}
