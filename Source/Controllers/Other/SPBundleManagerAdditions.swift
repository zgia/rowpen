//
//  SPBundleManagerAdditions.swift
//  RowPen
//
//  Created by Christopher Jensen-Reimann on 10/31/21.
//  Copyright © 2021 Christopher Jensen-Reimann.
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

import AppKit

public extension SPBundleManager {
    @objc func loadBundle(at: String) throws -> Dictionary<String, Any> {
        let data = try PropertyListSerialization.propertyList(
            from: try Data(contentsOf: URL(fileURLWithPath: at), options: .uncached),
            options: [],
            format: nil
        )
        guard let pList = data as? Dictionary<String, Any> else {
            throw NSError(domain: "SPBundleManagerExtensions", code: 0, userInfo: nil)
        }
        return pList
    }

    @objc(rebuildBundlesMenu:)
    func rebuildBundlesMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        if let items = bundleItems(forScope: SPBundleScopeDataTable) as? [[String: Any]], !items.isEmpty {
            let title = NSLocalizedString("Data Table", comment: "data table menu item label")
            let tableMenu = NSMenu(title: title)
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = tableMenu

            var categories: [String: NSMenu] = [:]
            for category in bundleCategories(forScope: SPBundleScopeDataTable) as? [String] ?? [] {
                let submenu = NSMenu(title: category)
                tableMenu.addItem(withTitle: category, action: nil, keyEquivalent: "").submenu = submenu
                categories[category] = submenu
            }

            for (index, item) in items.enumerated() {
                let category = item[SPBundleFileCategoryKey] as? String
                let parent = category.flatMap { categories[$0] } ?? tableMenu
                parent.addItem(commandMenuItem(item, scope: SPBundleScopeDataTable, index: index))
            }
        }

        let formatSQLUUID = "36E1F94D-D6C4-460A-A663-C694AF85E099"
        if let items = bundleItems(forScope: SPBundleScopeInputField) as? [[String: Any]],
           let index = items.firstIndex(where: { $0[SPBundleFileUUIDKey] as? String == formatSQLUUID }) {
            menu.addItem(commandMenuItem(items[index], scope: SPBundleScopeInputField, index: index))
        }
    }

    private func commandMenuItem(_ item: [String: Any], scope: String, index: Int) -> NSMenuItem {
        let shortcut = item[SPBundleInternKeyEquivalentKey] as? [Any]
        let menuItem = NSMenuItem(
            title: item[SPBundleInternLabelKey] as? String ?? "",
            action: #selector(bundleCommandDispatcher(_:)),
            keyEquivalent: shortcut?.first as? String ?? ""
        )
        if let modifiers = shortcut?.last as? NSNumber {
            menuItem.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: modifiers.uintValue)
        }
        menuItem.toolTip = item[SPBundleFileTooltipKey] as? String
        // The dispatcher resolves clicks by the command's index in the full scope list.
        menuItem.tag = 1_000_000 + index
        menuItem.representedObject = ["scope": scope, "key": item["key"] as? String ?? ""]
        return menuItem
    }
}

