//
//  SAExportOutputEncoding.swift
//  RowPen
//
//  Copyright © 2026 Sequel-Ace. All rights reserved.
//

import Foundation

/// The export formats that write text files. Mirrors the subset of `SPExportType`
/// (SPConstants.h) that has an exporter; SPExportController maps between the two.
@objc enum SAExportOutputFormat: Int {
    case sql
    case csv
    case xml
    case dot
}

/// Decides which encoding an exporter writes its output file in.
///
/// A file has one encoding. Which one depends on the format:
///
/// - SQLite SQL dumps are UTF-8 scripts.
/// - DOT files are UTF-8 as well; the exporter switches the connection the same way.
/// - XML files declare `encoding="utf-8"` in their prolog, so the body is UTF-8 too (#2637).
///   The XML exporter does not switch the connection: cells that arrive as raw bytes are decoded
///   with the connection encoding and re-encoded on the way out.
/// - CSV has no way to declare an encoding and follows the connection encoding.
@objc final class SAExportOutputEncoding: NSObject {

    private static let utf8 = String.Encoding.utf8.rawValue

    @objc(tabIdentifierForFormat:)
    static func tabIdentifier(for rawValue: UInt) -> String {
        switch rawValue {
        case UInt(SAExportOutputFormat.sql.rawValue): return "sql"
        case UInt(SAExportOutputFormat.xml.rawValue): return "xml"
        case UInt(SAExportOutputFormat.dot.rawValue): return "dot"
        default: return "csv"
        }
    }

    @objc(formatForTabIdentifier:)
    static func format(for identifier: String) -> Int {
        switch identifier {
        case "sql": return SAExportOutputFormat.sql.rawValue
        case "xml": return SAExportOutputFormat.xml.rawValue
        case "dot": return SAExportOutputFormat.dot.rawValue
        default: return SAExportOutputFormat.csv.rawValue
        }
    }

    /// - Parameters:
    ///   - format: The export format being written.
    ///   - connectionEncoding: The connection's `stringEncoding` at the time the exporters are set up.
    /// - Returns: The `NSStringEncoding` the exporter's `writeString:` has to use.
    @objc(outputEncodingForFormat:connectionEncoding:)
    static func outputEncoding(for format: SAExportOutputFormat, connectionEncoding: UInt) -> UInt {
        switch format {
        case .sql, .dot, .xml:
            return utf8
        case .csv:
            return connectionEncoding
        }
    }
}
