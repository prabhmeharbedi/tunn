import AppKit
import UniformTypeIdentifiers

/// Runs one video export at a time. It outlives the settings drawer, so closing the drawer does not stop it.
@MainActor
final class FilmExport: ObservableObject {
    enum Phase: Equatable {
        case idle
        case rendering(Double)
        case saved(URL)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    private var task: Task<Void, Never>?

    func chooseFileAndStart(_ film: SongFilm, cover: NSImage?, palette: AlbumPalette, format: SongFilmExporter.Format,
                            track: TrackInfo, position: Double) {
        guard task == nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "\(track.title) – \(format.label)".replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-") + ".mp4"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        start(film, cover: cover, palette: palette, format: format, range: format.range(duration: track.duration, position: position), to: url)
    }

    func start(_ film: SongFilm, cover: NSImage?, palette: AlbumPalette, format: SongFilmExporter.Format, range: ClosedRange<Double>, to url: URL) {
        guard task == nil else { return }
        phase = .rendering(0)
        task = Task { [weak self] in
            let result: Phase
            do {
                try await SongFilmExporter.export(film, cover: cover, palette: palette, format: format, range: range, to: url) { value in
                    Task { @MainActor in self?.report(value) }
                }
                result = .saved(url)
            } catch is CancellationError {
                result = .idle
            } catch {
                result = .failed(error.localizedDescription)
            }
            self?.task = nil
            self?.phase = result
        }
    }

    func cancel() { task?.cancel() }

    private func report(_ value: Double) {
        if case .rendering = phase { phase = .rendering(value) }
    }
}
