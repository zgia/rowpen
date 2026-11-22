//
//  Created by Codex on 2026-02-25.
//  Copyright © 2026 Sequel-Ace. All rights reserved.
//

import XCTest

final class SPBundleManagerAdditionsTests: XCTestCase {

    func testUpgradingSkipsRetiredDefaultsAndKeepsUserCommands() {
        let retired = "AC45C093-9157-4E18-9683-C94415995935"
        let formatter = "36E1F94D-D6C4-460A-A663-C694AF85E099"
        XCTAssertTrue(SABundleVersionUpdater.shouldSkipRetiredDefault(["uuid": retired, "isDefaultBundle": true]))
        XCTAssertFalse(SABundleVersionUpdater.shouldSkipRetiredDefault(["uuid": retired, "isDefaultBundle": true, "defaultBundleWasModified": true]))
        XCTAssertFalse(SABundleVersionUpdater.shouldSkipRetiredDefault(["uuid": retired]))
        XCTAssertFalse(SABundleVersionUpdater.shouldSkipRetiredDefault(["uuid": formatter, "isDefaultBundle": true]))
    }

    func testShouldUpdateDefaultBundleWhenBundledVersionIsHigher() {
        XCTAssertTrue(
            SABundleVersionUpdater.shouldUpdateDefaultBundle(
                installedVersion: NSNumber(value: 2),
                bundledVersion: NSNumber(value: 3)
            )
        )
    }

    func testShouldNotUpdateDefaultBundleWhenVersionsAreEqual() {
        XCTAssertFalse(
            SABundleVersionUpdater.shouldUpdateDefaultBundle(
                installedVersion: NSNumber(value: 3),
                bundledVersion: NSNumber(value: 3)
            )
        )
    }

    func testShouldNotUpdateDefaultBundleWhenInstalledVersionIsHigher() {
        XCTAssertFalse(
            SABundleVersionUpdater.shouldUpdateDefaultBundle(
                installedVersion: NSNumber(value: 4),
                bundledVersion: NSNumber(value: 3)
            )
        )
    }

    func testShouldUpdateDefaultBundleWhenInstalledVersionIsMissing() {
        XCTAssertTrue(
            SABundleVersionUpdater.shouldUpdateDefaultBundle(
                installedVersion: nil,
                bundledVersion: NSNumber(value: 1)
            )
        )
    }

    func testShouldNotUpdateDefaultBundleWhenBundledVersionIsMissing() {
        XCTAssertFalse(
            SABundleVersionUpdater.shouldUpdateDefaultBundle(
                installedVersion: NSNumber(value: 3),
                bundledVersion: nil
            )
        )
    }

    func testUniqueBundleInstallPathReturnsDefaultPathWhenNotTaken() throws {
        let fileManager = FileManager.default
        let tempDir = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fileManager.removeItem(at: tempDir) }
        try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let bundleName = "CopyasMarkdown.saBundle"
        let expectedPath = tempDir.appendingPathComponent(bundleName).path
        let uniquePath = SABundleVersionUpdater.uniqueBundleInstallPath(in: tempDir.path, bundleName: bundleName)

        XCTAssertEqual(uniquePath, expectedPath)
    }

    func testUniqueBundleInstallPathKeepsExtensionWhenDefaultPathExists() throws {
        let fileManager = FileManager.default
        let tempDir = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fileManager.removeItem(at: tempDir) }
        try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let bundleName = "CopyasMarkdown.saBundle"
        let existingPath = tempDir.appendingPathComponent(bundleName)
        try fileManager.createDirectory(at: existingPath, withIntermediateDirectories: true)

        let uniquePath = SABundleVersionUpdater.uniqueBundleInstallPath(in: tempDir.path, bundleName: bundleName)
        let uniqueName = (uniquePath as NSString).lastPathComponent

        XCTAssertNotEqual(uniquePath, existingPath.path)
        XCTAssertTrue(uniqueName.hasPrefix("CopyasMarkdown_"))
        XCTAssertEqual((uniqueName as NSString).pathExtension, "saBundle")
        XCTAssertFalse(fileManager.fileExists(atPath: uniquePath))
    }
}
