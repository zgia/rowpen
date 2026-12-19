import XCTest

final class SAAutoIncrementRuleSupportTests: XCTestCase {
    func testResetTargetsSequenceRowIDAndStoresPreviousValue() throws {
        let sql = try XCTUnwrap(SAAutoIncrementRuleSupport.resetSQL(forTable: "comment", inDatabase: "main", nextValue: 1))
        XCTAssertTrue(sql.contains(#"VALUES ((SELECT rowid FROM "main".sqlite_sequence WHERE name = 'comment'), 'comment', 0)"#))
        XCTAssertTrue(sql.contains("ON CONFLICT(rowid) DO UPDATE SET seq = excluded.seq"))
    }

    func testResetQuotesSchemaAndTableAndPreservesLargeIDs() throws {
        let sql = try XCTUnwrap(SAAutoIncrementRuleSupport.resetSQL(
            forTable: "it's", inDatabase: "a\"b", nextValue: NSNumber(value: Int64.max)
        ))
        XCTAssertTrue(sql.contains(#"INSERT INTO "a""b".sqlite_sequence"#))
        XCTAssertTrue(sql.contains(#"FROM "a""b".sqlite_sequence WHERE name = 'it''s'), 'it''s', 9223372036854775806"#))
    }

    func testResetRejectsInvalidNextIDs() {
        for value: NSNumber in [0, -1, 1.5, NSNumber(value: UInt64.max)] {
            XCTAssertNil(SAAutoIncrementRuleSupport.resetSQL(forTable: "comment", inDatabase: "main", nextValue: value))
        }
    }

    func testRecognizesAutoIncrementExtraValueForIndexPrompt() {
        XCTAssertTrue(SAAutoIncrementRuleSupport.isAutoIncrementExtraValue("AUTO_INCREMENT"))
        XCTAssertTrue(SAAutoIncrementRuleSupport.isAutoIncrementExtraValue(" auto_increment\n"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.isAutoIncrementExtraValue("serial default value"))
    }

    func testRecognizesSQLite84RestrictedAutoIncrementExtraValues() {
        XCTAssertTrue(SAAutoIncrementRuleSupport.isSQLite84AutoIncrementRuleExtraValue("AUTO_INCREMENT"))
        XCTAssertTrue(SAAutoIncrementRuleSupport.isSQLite84AutoIncrementRuleExtraValue(" auto_increment\n"))
        XCTAssertTrue(SAAutoIncrementRuleSupport.isSQLite84AutoIncrementRuleExtraValue("serial default value"))
    }

    func testRejectsNonAutoIncrementExtraValues() {
        XCTAssertFalse(SAAutoIncrementRuleSupport.isAutoIncrementExtraValue("DEFAULT_GENERATED"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.isAutoIncrementExtraValue("on update CURRENT_TIMESTAMP"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.isAutoIncrementExtraValue(""))
        XCTAssertFalse(SAAutoIncrementRuleSupport.isAutoIncrementExtraValue(NSNull()))
        XCTAssertFalse(SAAutoIncrementRuleSupport.isSQLite84AutoIncrementRuleExtraValue("DEFAULT_GENERATED"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.isSQLite84AutoIncrementRuleExtraValue("on update CURRENT_TIMESTAMP"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.isSQLite84AutoIncrementRuleExtraValue(""))
        XCTAssertFalse(SAAutoIncrementRuleSupport.isSQLite84AutoIncrementRuleExtraValue(NSNull()))
    }

    func testAllowsIntegerFieldTypes() {
        XCTAssertTrue(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("TINYINT"))
        XCTAssertTrue(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("smallint"))
        XCTAssertTrue(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("MEDIUMINT(9)"))
        XCTAssertTrue(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement(" INT(11) UNSIGNED "))
        XCTAssertTrue(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("integer"))
        XCTAssertTrue(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("BIGINT(20)\nUNSIGNED"))
    }

    func testAllowsIntegerFieldTypeAliases() {
        XCTAssertTrue(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("BOOL"))
        XCTAssertTrue(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement(" boolean "))
    }

    func testRejectsNonIntegerFieldTypes() {
        XCTAssertFalse(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement(nil))
        XCTAssertFalse(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement(""))
        XCTAssertFalse(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("DECIMAL(10,2)"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("DOUBLE"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("FLOAT"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("VARCHAR(255)"))
        XCTAssertFalse(SAAutoIncrementRuleSupport.fieldTypeAllowsAutoIncrement("TIMESTAMP"))
    }
}
