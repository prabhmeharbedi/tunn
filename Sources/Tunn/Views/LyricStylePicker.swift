import SwiftUI

/// The lyric styles as menu items, for the player and the menu bar.
struct LyricStylePicker: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        section("Full Picture", LyricStyle.scenes)
        section("Beside the Cover", LyricStyle.columns)
    }

    private func section(_ title: String, _ styles: [LyricStyle]) -> some View {
        Picker(title, selection: $settings.lyricStyle.animation(.easeInOut(duration: 0.25))) {
            ForEach(styles) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.inline)
    }
}
