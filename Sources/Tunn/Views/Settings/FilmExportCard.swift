import SwiftUI

struct FilmExportCard: View {
    @ObservedObject var films: SongFilmStudio
    @ObservedObject var export: FilmExport
    let settings: AppSettings
    let music: MusicMonitor
    let theme: SettingsTheme

    var body: some View {
        SettingsCard(title: "Save as Video", theme: theme) {
            switch export.phase {
            case .rendering(let progress):
                ProgressView(value: progress) { Text("Rendering… \(Int(progress * 100))%") }
                SettingsPillButton(title: "Cancel", theme: theme) { export.cancel() }
            case .saved(let url):
                Text("Saved \(url.lastPathComponent)").lineLimit(2)
                SettingsPillButton(title: "Show in Finder", theme: theme) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                buttons
            case .failed(let reason):
                Text(reason).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                buttons
            case .idle:
                buttons
            }
            Text("An MP4 of this film, made on your Mac. It has no sound: add the song in Instagram or your editor. The clip starts at the current moment.")
                .font(.caption).foregroundStyle(theme.ink.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var buttons: some View {
        HStack {
            ForEach(SongFilmExporter.Format.allCases) { format in
                SettingsPillButton(title: format.label, theme: theme) {
                    guard let film = films.film else { return }
                    export.chooseFileAndStart(film, cover: music.artwork, palette: settings.effectivePalette(from: music.palette), format: format,
                                              track: music.currentTrack, position: music.timeline.position)
                }
            }
        }
        .disabled(films.film == nil)
        .help(films.film == nil ? "Play a song first" : "")
    }
}
