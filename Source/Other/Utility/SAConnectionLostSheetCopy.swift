//
//  SAConnectionLostSheetCopy.swift
//  RowPen
//
//  Copyright (c) 2026 Sequel-Ace. All rights reserved.
//
//  Permission is hereby granted, free of charge, to any person
//  obtaining a copy of this software and associated documentation
//  files (the "Software"), to deal in the Software without
//  restriction, including without limitation the rights to use,
//  copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the
//  Software is furnished to do so, subject to the following
//  conditions:
//
//  The above copyright notice and this permission notice shall be
//  included in all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
//  EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
//  OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
//  NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
//  HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
//  WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
//  FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
//  OTHER DEALINGS IN THE SOFTWARE.
//

import Foundation

/// Title and message shown by the connection lost sheet.
@objc final class SAConnectionLostSheetCopy: NSObject {

    @objc let title: String
    @objc let message: String

    init(title: String, message: String) {
        self.title = title
        self.message = message
        super.init()
    }

    // MARK: - Button Titles

    @objc static var reconnectButtonTitle: String {
        NSLocalizedString("Reconnect", comment: "Connection lost sheet: reconnect button")
    }

    @objc static var closeConnectionButtonTitle: String {
        NSLocalizedString("Close connection", comment: "Connection lost sheet: close connection button")
    }

    // MARK: - Copy

    /// Builds the copy shown when the database file can no longer be used.
    @objc static func make() -> SAConnectionLostSheetCopy {
        SAConnectionLostSheetCopy(title: defaultTitle, message: defaultMessage)
    }

    // MARK: - Strings

    static var defaultTitle: String {
        NSLocalizedString("Connection Lost", comment: "Connection lost sheet: default title")
    }

    static var defaultMessage: String {
        NSLocalizedString("RowPen can no longer use this SQLite database. The file may have been moved, deleted, or replaced.",
                          comment: "Connection lost sheet: default message for a SQLite database")
    }

}
