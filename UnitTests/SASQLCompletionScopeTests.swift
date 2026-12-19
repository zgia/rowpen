import XCTest

final class SASQLCompletionScopeTests: XCTestCase {
    private let structure: NSDictionary = [
        "c|main": ["c|main|Users": ["c|main|Users|users": "TEXT"], "c|main|shared": [:]],
        "c|aux": ["c|aux|shared": [:], "c|aux|logs": [:]],
        "c|other": "other"
    ]

    private func scope(_ table: String?, database: String? = nil) -> SASQLCompletionScope {
        SASQLCompletionScope(structure: structure, connectionID: "c", currentDatabaseKey: "c|main",
                             database: database, table: table, delimiter: "|")
    }

    func testUniqueTableKeepsSpellingAndIgnoresColumns() {
        let result = scope("users")
        XCTAssertEqual(result.databaseKey, "c|main")
        XCTAssertEqual(result.tableKey, "c|main|Users")
    }

    func testDatabaseQualifierIncludesUnloadedSchemas() {
        XCTAssertEqual(scope("AUX").databaseKey, "c|aux")
        XCTAssertEqual(scope("other").databaseKey, "c|other")
        XCTAssertNil(scope("aux").tableKey)
    }

    func testAmbiguousUnknownAndNonlocalTablesDoNotNarrowSuggestions() {
        for name in ["shared", "unknown", "logs", "", nil] {
            XCTAssertNil(scope(name).databaseKey)
            XCTAssertNil(scope(name).tableKey)
        }
    }

    func testExplicitDatabaseDisambiguatesTable() {
        XCTAssertEqual(scope("shared", database: "aux").tableKey, "c|aux|shared")
        XCTAssertNil(scope("missing", database: "aux").tableKey)
        XCTAssertEqual(scope("missing", database: "aux").databaseKey, "c|aux")
    }

    func testColumnMetadataIncludesOnlyVisibleCompletionDetails() {
        let table = SASQLCompletionScope.table(metadata: [
            [0, "id", "INTEGER", 1, NSNull(), 1, 0, 0, 1],
            [1, "full name", "TEXT", 0, NSNull(), 0, 2, 0, 0],
            [2, NSNull()]
        ], key: "c|main|Users", type: 1, delimiter: "|")
        XCTAssertEqual(table["  struct_type  "] as? Int, 1)
        XCTAssertEqual(table["c|main|Users|id"] as? String, "INTEGER PRI")
        XCTAssertEqual(table["c|main|Users|full name"] as? String, "TEXT")
        XCTAssertEqual(table.count, 3)
    }
}
