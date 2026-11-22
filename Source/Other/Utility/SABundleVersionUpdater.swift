//
//  Created by Codex on 2026-02-25.
//  Copyright © 2026 Sequel-Ace. All rights reserved.
//

import Foundation

@objcMembers final class SABundleVersionUpdater: NSObject {
    // Old releases installed these defaults into Application Support.
    private static let retiredDefaultUUIDs: Set<String> = [
        "CDAC825A-AE80-4544-9DBB-8E68A5C540D0", // Copy Single Line Quoted
        "AC45C093-9157-4E18-9683-C94415995935", // DB Report
        "4E0126ED-3AC6-4BB5-B836-5F9718FE36D5", // Deserialize PHP
        "C73F7EA3-4CDC-4F3F-B9EE-FEED7E3F0B71", // Lorem Ipsum Paragraph
        "8F858F4D-9DCC-488A-B01C-D9F7FA32FE32", // Lorem Ipsum Two Words
        "8CAA33B3-D168-47FC-A9BE-EA5A8576E380", // MD5 Hash
        "8F406B0A-23A4-4436-A348-E248A61BA59C", // Open Selected Table
        "19F272BA-1369-48A7-B10A-4F25EF5B9DD3", // SHA1 Hash
        "87FD8A4F-90AA-4020-9E0B-8CDD05764D08", // Toggle JSON Format
        "A67BDE10-0A76-45C2-98DB-B35AC731E8DA"  // Wrap In Delimiter
    ]

    @objc(shouldSkipRetiredDefault:)
    static func shouldSkipRetiredDefault(_ command: [String: Any]) -> Bool {
        guard command["isDefaultBundle"] as? Bool == true,
              command["defaultBundleWasModified"] as? Bool != true,
              let uuid = command["uuid"] as? String else { return false }
        return retiredDefaultUUIDs.contains(uuid)
    }

    /// Returns true when a bundled default should replace an installed default bundle.
    /// Missing versions are treated as 0 to allow forward migrations.
    static func shouldUpdateDefaultBundle(installedVersion: NSNumber?, bundledVersion: NSNumber?) -> Bool {
        let installed = installedVersion?.intValue ?? 0
        let bundled = bundledVersion?.intValue ?? 0
        return bundled > installed
    }

    @objc(uniqueBundleInstallPathInDirectory:bundleName:)
    static func uniqueBundleInstallPath(in directory: String, bundleName: String) -> String {
        uniqueBundleInstallPath(in: directory, bundleName: bundleName, fileManager: .default)
    }

    static func uniqueBundleInstallPath(in directory: String, bundleName: String, fileManager: FileManager) -> String {
        let defaultPath = (directory as NSString).appendingPathComponent(bundleName)
        if !fileManager.fileExists(atPath: defaultPath) {
            return defaultPath
        }

        let baseName = (bundleName as NSString).deletingPathExtension
        let extensionName = (bundleName as NSString).pathExtension

        var candidatePath: String
        repeat {
            let suffix = UInt32.random(in: 0...UInt32.max)
            if extensionName.isEmpty {
                candidatePath = (directory as NSString).appendingPathComponent("\(baseName)_\(suffix)")
            } else {
                candidatePath = (directory as NSString).appendingPathComponent("\(baseName)_\(suffix).\(extensionName)")
            }
        } while fileManager.fileExists(atPath: candidatePath)

        return candidatePath
    }
}
