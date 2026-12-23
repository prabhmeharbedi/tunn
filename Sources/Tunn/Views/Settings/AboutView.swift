import SwiftUI

private enum ProjectLink {
    static let source = URL(string: "https://github.com/prabhmeharbedi/tunn")!
    static let problem = URL(string: "https://github.com/prabhmeharbedi/tunn/issues/new/choose")!
    static let changes = URL(string: "https://github.com/prabhmeharbedi/tunn/blob/main/CHANGELOG.md")!
    static let instagram = URL(string: "https://www.instagram.com/prabhmeharbedi/")!
    static let linkedIn = URL(string: "https://www.linkedin.com/in/prabhmeharbedi/")!
    static let lyrics = URL(string: "https://lrclib.net")!
}

struct AboutView: View {
    @ObservedObject var settings: AppSettings
    let updates: UpdateChecker
    let theme: SettingsTheme

    var body: some View {
        SettingsCard(title: "About", theme: theme) {
            HStack(spacing: 12) {
                Image(nsImage: NSImage(named: "AppIcon") ?? NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Tunn").font(.system(size: 18, weight: .bold))
                        note("say it like “tune”")
                    }
                    note("Lyrics, light and living artwork for the music on your Mac.")
                }
            }
            UpdateSettingsRows(settings: settings, updates: updates, theme: theme)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Made by Prabhmehar Bedi").font(.system(size: 13, weight: .semibold))
                HStack(spacing: 14) {
                    link("Instagram", ProjectLink.instagram)
                    link("LinkedIn", ProjectLink.linkedIn)
                }
            }
            Divider()
            note("Tunn is free and open source under the GPL-3.0 license. Anyone can help make it better.")
            HStack(spacing: 14) {
                link("Source code", ProjectLink.source)
                link("What's new", ProjectLink.changes)
                link("Report a problem", ProjectLink.problem)
            }
            Divider()
            HStack(spacing: 4) {
                note("Lyrics come from")
                link("LRCLIB", ProjectLink.lyrics)
            }
            note("No account, no analytics. Song details are sent to the lyrics and artwork services you use. Audio never leaves this Mac.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(theme.ink.opacity(0.65))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Link(destination: url) {
            Text(title).font(.caption.weight(.semibold)).underline().foregroundStyle(theme.ink)
        }
        .fixedSize()
    }
}
