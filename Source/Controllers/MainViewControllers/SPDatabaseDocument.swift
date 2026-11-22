//
//  SPDatabaseDocument.swift
//  RowPen
//
//  Created by Jakub Kašpar on 11.03.2021.
//  Copyright © 2020-2022 Sequel-Ace. All rights reserved.
//

import AppKit

// MARK: - SADatabaseDocumentProviding

// SPDatabaseDocument conforms to SADatabaseDocumentProviding.
// All requirements are satisfied by the ObjC declarations in SPDatabaseDocument.h.
// If a requirement is not visible to Swift, we add an explicit forwarding stub below.
// isProcessing property requirement is satisfied by the ObjC @property (readwrite) BOOL isProcessing.
extension SPDatabaseDocument: SADatabaseDocumentProviding {}

// MARK: - SATaskManaging

// SPDatabaseDocument conforms to SATaskManaging.
// All methods are implemented in SPDatabaseDocument.m.
// The ObjC method names map directly to the protocol requirements:
//   startTask(withDescription:) -> startTaskWithDescription:
//   endTask -> endTask
//   setTaskPercentage(_:) -> setTaskPercentage:
//   setTaskProgressToIndeterminate(afterDelay:) -> setTaskProgressToIndeterminateAfterDelay:
//   enableTaskCancellation(withTitle:callbackObject:callbackFunction:) -> enableTaskCancellationWithTitle:callbackObject:callbackFunction:
//   disableTaskCancellation -> disableTaskCancellation
//   isWorking -> isWorking
//   setDatabaseListIsSelectable(_:) -> setDatabaseListIsSelectable:
//   setTaskDescription(_:) -> setTaskDescription:
// The protocol requirements use @objc(...) to bind each Swift method to the
// exact existing ObjC selector on SPDatabaseDocument (declared in
// SPDatabaseDocument.h / implemented in SPDatabaseDocument.m), so conformance
// is satisfied directly by those ObjC methods — no forwarding stub needed.
//
// The previous stubs recursed: a Swift method marked @objc with the same
// selector as the ObjC method it tried to call ends up pointing at itself
// in the class method table, so `method(for:)` (or a regular Swift call)
// dispatches straight back into the stub until the stack overflows.
extension SPDatabaseDocument: SATaskManaging {}

// MARK: - SATaskControllerDelegate

// SPDatabaseDocument hosts the SATaskController extracted in Phase A2.
// `taskParentWindow` and `taskControllerDidRequestCancellation` are
// implemented in SPDatabaseDocument.m (they reach into the live SQLite
// connection and the parent window controller).
extension SPDatabaseDocument: SATaskControllerDelegate {}

extension SPDatabaseDocument {
    @objc func checkTable() { maintainSelectedTables(check: true) }
    @objc func analyzeTable() { maintainSelectedTables(check: false) }

    private func maintainSelectedTables(check: Bool) {
        guard let sqliteConnection = getConnection(), let schema = database(),
              let tables = tablesListInstance.selectedTableItems() as? [String], !tables.isEmpty else { return }
        let title = check ? NSLocalizedString("Check Table Integrity", comment: "Table menu")
                          : NSLocalizedString("Analyze Tables", comment: "Table menu")
        startTask(withDescription: title)
        DispatchQueue.global(qos: .userInitiated).async {
            let messages = Self.maintenanceResults(sqliteConnection, schema: schema, tables: tables, check: check)
            DispatchQueue.main.async {
                self.endTask()
                let alert = NSAlert()
                alert.messageText = title
                alert.informativeText = messages.joined(separator: "\n")
                if let window = self.parentWindowControllerWindow() { alert.beginSheetModal(for: window) }
            }
        }
    }

    private static func maintenanceResults(_ sqliteConnection: SADatabaseConnection, schema: String, tables: [String], check: Bool) -> [String] {
        func identifier(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return tables.flatMap { table -> [String] in
            do {
                if check {
                    let rows = try sqliteConnection.rows(forSQL: "PRAGMA \(identifier(schema)).integrity_check(\(identifier(table)))")
                    return rows.compactMap { ($0.first as? String).map { "\(table): \($0)" } }
                } else {
                    _ = try sqliteConnection.rows(forSQL: "ANALYZE \(identifier(schema)).\(identifier(table))")
                    return ["\(table): \(NSLocalizedString("OK", comment: "Table successfully analyzed"))"]
                }
            } catch { return ["\(table): \(error.localizedDescription)"] }
        }
    }
}

// MARK: - Save Accessory

extension SPDatabaseDocument {
    @objc func prepareSaveAccessoryView(panel: NSSavePanel) {
        guard Bundle.main.loadNibNamed("SASaveSPFAccessory", owner: self, topLevelObjects: nil) else {
            Swift.print("❌ SaveSPFAccessory accessory dialog could not be loaded.")
            return
        }

        guard let appDelegate = NSApp.delegate as? SPAppController else {
            return
        }

        let sessionData = appDelegate.spfSessionDocData()

        // Restore accessory view settings if possible
        if let auto_connect = sessionData?["auto_connect"] as? Bool {
            saveConnectionAutoConnect?.state = auto_connect ? .on : .off
        }
        if let encrypted = sessionData?["encrypted"] as? Bool {
            saveConnectionEncrypt?.state = encrypted ? .on : .off
        }
        if let include_session = sessionData?["include_session"] as? Bool {
            saveConnectionIncludeData?.state = include_session ? .on : .off
        }
        if let save_editor_content = sessionData?["save_editor_content"] as? Bool {
            saveConnectionIncludeQuery?.state = save_editor_content ? .on : .off
        } else {
            saveConnectionIncludeQuery?.state = .on
        }
    }
}
