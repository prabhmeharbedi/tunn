import Combine
import Foundation

/// Keeps the film for the current song ready while the Song Film stage is chosen.
@MainActor
final class SongFilmStudio: ObservableObject {
    @Published private(set) var film: SongFilm?
    let export = FilmExport()

    private var subscription: AnyCancellable?

    func bind(settings: AppSettings, music: MusicMonitor, lyrics: LyricsService) {
        subscription = Publishers.CombineLatest3(
            settings.$stageBackdrop.removeDuplicates(), music.$currentTrack.removeDuplicates(), lyrics.$lines.removeDuplicates()
        )
        .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
        .sink { [weak self] stage, track, lines in
            let isShown = stage == .songFilm && track.source != .none
            self?.film = isShown ? FilmDirector.film(for: track, lines: lines) : nil
        }
    }
}
