//
//  SAAboutWindowController.swift
//  RowPen
//
//  Created as part of the XIB to SwiftUI migration.
//  Copyright © 2024-2026 Sequel-Ace. All rights reserved.
//

import SwiftUI

@objc final class SAAboutWindowController: NSWindowController {

    @objc convenience init(delegate: NSWindowDelegate?) {
        let hostingController = NSHostingController(rootView: SAAboutView())
        let window = NSWindow(contentViewController: hostingController)
        window.title = NSLocalizedString("About RowPen", comment: "About window title")
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.center()
        window.delegate = delegate
        self.init(window: window)
    }
}
