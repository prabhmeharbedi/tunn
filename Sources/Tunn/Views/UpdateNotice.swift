import SwiftUI

/// Shown on the stage with the other controls, so it fades away with them.
struct UpdateNotice: View {
    @ObservedObject var updates: UpdateChecker
    let ink: Color
    let isLight: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let version = updates.announced {
            HStack(spacing: 10) {
                Text("Tunn \(version.description) is available")
                    .font(.system(size: 12, weight: .medium))
                Button("Download") { openURL(UpdateChecker.releasesPage) }
                    .font(.system(size: 12, weight: .bold))
                Button { updates.dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .help("Hide until the next version")
                .accessibilityLabel("Hide until the next version")
            }
            .buttonStyle(.plain)
            .foregroundStyle(ink.opacity(0.9))
            .fixedSize()
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .liquidGlassCapsule(tint: isLight ? Color.white.opacity(0.45) : Color.black.opacity(0.22), interactive: true)
        }
    }
}

struct UpdateMenuItem: View {
    @ObservedObject var updates: UpdateChecker
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let version = updates.available {
            Button("Download Tunn \(version.description)...") { openURL(UpdateChecker.releasesPage) }
            Divider()
        }
    }
}

struct UpdateSettingsRows: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var updates: UpdateChecker
    let theme: SettingsTheme
    @Environment(\.openURL) private var openURL

    private var detail: String? {
        if let version = updates.available { return "Tunn \(version.description) is available." }
        switch updates.status {
        case .idle: return nil
        case .checking: return "Checking…"
        case .upToDate: return "You have the latest version."
        case .failed: return "Could not reach GitHub. Try again later."
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Version \(AppInfo.version)")
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(theme.ink.opacity(0.65))
                }
            }
            Spacer()
            if updates.available != nil {
                SettingsPillButton(title: "Download", theme: theme) { openURL(UpdateChecker.releasesPage) }
            } else if updates.canCheck {
                SettingsPillButton(title: "Check Now", theme: theme) { Task { await updates.check() } }
            }
        }
        Toggle("Tell me about new versions", isOn: $settings.checksForUpdates)
    }
}
