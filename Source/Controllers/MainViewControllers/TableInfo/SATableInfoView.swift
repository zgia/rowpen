import SwiftUI

/// Observable backing store for the table-info pane.
@objc final class SATableInfoModel: NSObject, ObservableObject {
    @Published var tableName: String = ""
    @Published var rowCount: Int64?
    @Published var createSyntax: String = ""

    @objc(updateWithTableName:rows:createSyntax:)
    func update(tableName: String?, rows: Any?, createSyntax sql: String?) {
        let name = tableName ?? ""
        let rowCount = (rows as? NSNumber)?.int64Value ?? (rows as? String).flatMap(Int64.init)
        let createSyntax = sql ?? ""
        if self.tableName != name { self.tableName = name }
        if self.rowCount != rowCount { self.rowCount = rowCount }
        if self.createSyntax != createSyntax { self.createSyntax = createSyntax }
    }
}

/// Minimal, self-sized table-info pane: a summary line plus the CREATE statement.
struct SATableInfoView: View {
    @ObservedObject var model: SATableInfoModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(model.tableName.isEmpty ? " " : model.tableName)
                    .font(.headline)
                if let count = model.rowCount {
                    Text(String(format: NSLocalizedString("%@ rows in table", comment: "table info row count"), count.formatted()))
                        .foregroundStyle(.secondary)
                }
            }

            Text(NSLocalizedString("Create syntax:", comment: "table info create syntax"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ScrollView {
                Text(model.createSyntax)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// ObjC bridge: the SwiftUI view is a struct, so expose a factory.
@objc final class SATableInfoViewFactory: NSObject {
    @objc static func makeHostingView(withModel model: SATableInfoModel) -> NSView {
        NSHostingView(rootView: SATableInfoView(model: model))
    }
}
