import SwiftUI

private enum SAAppLanguage: String {
    case system, english = "en", simplifiedChinese = "zh-Hans", traditionalChinese = "zh-Hant"

    static var saved: Self {
        // The search list also includes the user's global languages. Only an
        // application-domain value represents an explicit choice for RowPen.
        guard let id = Bundle.main.bundleIdentifier,
              let languages = UserDefaults.standard.persistentDomain(forName: id)?["AppleLanguages"] as? [String],
              !languages.isEmpty else { return .system }
        let supported = [Self.english.rawValue, Self.simplifiedChinese.rawValue, Self.traditionalChinese.rawValue]
        let preferred = Bundle.preferredLocalizations(from: supported, forPreferences: languages)
        return preferred.first.flatMap(Self.init(rawValue:)) ?? .system
    }

    func save() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
        }
    }
}

private struct SAInterfacePreferencesView: View {
    @State private var language = SAAppLanguage.saved
    @AppStorage(SAAppearancePreference.preferenceKey) private var appearance = 0

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text("App Language")
                    .frame(width: 150, alignment: .trailing)
                HStack(spacing: 10) {
                    Picker("App Language", selection: $language) {
                        Text("Follow System").tag(SAAppLanguage.system)
                        Text("English").tag(SAAppLanguage.english)
                        Text("简体中文").tag(SAAppLanguage.simplifiedChinese)
                        Text("繁體中文").tag(SAAppLanguage.traditionalChinese)
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: language) { $0.save() }

                    Text("Takes effect when you reopen RowPen.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            GridRow {
                Text("Appearance")
                    .frame(width: 150, alignment: .trailing)
                Picker("Appearance", selection: $appearance) {
                    Text("Follow System").tag(0)
                    Text("Light").tag(1)
                    Text("Dark").tag(2)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Hosts the two SwiftUI rows inside the General preference pane's nib.
@objc(SAInterfacePreferencesHostView)
final class SAInterfacePreferencesHostView: NSView {
    override func awakeFromNib() {
        super.awakeFromNib()
        let host = NSHostingView(rootView: SAInterfacePreferencesView())
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.topAnchor.constraint(equalTo: topAnchor),
            host.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}
