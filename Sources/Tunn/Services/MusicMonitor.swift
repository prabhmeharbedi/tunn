import Foundation
import AppKit
import SwiftUI
import QuartzCore
import IOKit.pwr_mgt

/// Isolated high-frequency playback timeline so scrubbers and active lyrics
/// tick smoothly at 30fps without invalidating the entire StudioDashboardView hierarchy!
@MainActor
final class PlaybackTimeline: ObservableObject {
    @Published var position: Double = 0
}

@MainActor
final class MusicMonitor: ObservableObject {
    let timeline = PlaybackTimeline()
    let films = SongFilmStudio()
    @Published var currentTrack: TrackInfo = .placeholder
    @Published var isPlaying: Bool = false
    var playbackPosition: Double {
        get { timeline.position }
        set {
            if abs(timeline.position - newValue) > 0.0005 {
                timeline.position = newValue
            }
        }
    }
    @Published var artwork: NSImage? = nil
    @Published var palette: AlbumPalette = .default
    @Published var spotifyStatus: AutomationStatus = .unknown
    @Published var appleMusicStatus: AutomationStatus = .unknown
    @Published var catalogResults: [CatalogTrack] = []
    @Published var isSearchingCatalog: Bool = false

    var onTrackChanged: ((TrackInfo) -> Void)?

    private let scriptQueue = DispatchQueue(label: "com.tunn.applescript", qos: .utility)
    private var pollTimer: Timer?
    private var smoothTimer: Timer?
    private var distributedObservers: [NSObjectProtocol] = []
    private var sightObserver: NSObjectProtocol?
    private var lastPoll: CFTimeInterval = 0
    private var clock = PlaybackClock()
    private var pollInFlight = false
    private var needsAnotherPoll = false
    private var controlGeneration = 0
    private var lastArtworkKey: String = ""
    private var artworkTask: Task<Void, Never>?
    private var failedPolls = 0
    private static let failedPollsBeforeIdle = 3
    private static let artworkRetryDelays = [4.0, 15, 45]
    private var defaultDockIcon: NSImage?
    private var sleepAssertionID: IOPMAssertionID = 0
    private var hasSleepAssertion: Bool = false
    private weak var settings: AppSettings?

    init() {
        defaultDockIcon = NSApplication.shared.applicationIconImage
    }

    func attach(settings: AppSettings) {
        self.settings = settings
        // Connecting on the welcome screen can load a song before settings are attached.
        if currentTrack.source != .none {
            settings.selectTrack(currentTrack)
            updateKeepAwake()
            updateDockIcon()
        }
    }

    func start(settings: AppSettings) {
        attach(settings: settings)
        pollNow()

        pollTimer?.invalidate()
        let pTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollIfDue()
            }
        }
        pTimer.tolerance = 0.15
        RunLoop.main.add(pTimer, forMode: .common)
        pollTimer = pTimer

        // Instant zero-CPU wakeup on Spotify / Apple Music play, pause, seek, and track changes
        let dnc = DistributedNotificationCenter.default()
        for obs in distributedObservers { dnc.removeObserver(obs) }
        distributedObservers = [
            dnc.addObserver(forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.playerChanged() }
            },
            dnc.addObserver(forName: NSNotification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.playerChanged() }
            },
            dnc.addObserver(forName: NSNotification.Name("com.apple.iTunes.playerInfo"), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.playerChanged() }
            }
        ]

        // Catch up at once when a window comes back into sight.
        sightObserver.map(NotificationCenter.default.removeObserver)
        sightObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.windowSightChanged() }
        }

        smoothTimer?.invalidate()
        let sTimer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickSmoothPosition()
            }
        }
        sTimer.tolerance = 0.005
        RunLoop.main.add(sTimer, forMode: .common)
        smoothTimer = sTimer
    }

    func stop() {
        pollTimer?.invalidate()
        smoothTimer?.invalidate()
        let dnc = DistributedNotificationCenter.default()
        for obs in distributedObservers { dnc.removeObserver(obs) }
        distributedObservers.removeAll()
        sightObserver.map(NotificationCenter.default.removeObserver)
        sightObserver = nil
        releaseSleepAssertion()
    }

    private func tickSmoothPosition() {
        // With no window to see, the once-a-second check of the player is enough.
        guard isPlaying, WindowVisibility.isAnyWindowVisible else { return }
        playbackPosition = currentPosition
    }

    /// Where the song is now. `playbackPosition` stands still while no window can be seen.
    private var currentPosition: Double {
        clock.position(at: CACurrentMediaTime(), duration: currentTrack.duration)
    }

    func updateKeepAwake() {
        let shouldPreventSleep = (settings?.keepScreenAwake ?? false) && isPlaying
        if shouldPreventSleep && !hasSleepAssertion {
            let reason = "Tunn keeping screen awake while music plays" as CFString
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &sleepAssertionID
            )
            hasSleepAssertion = (result == kIOReturnSuccess)
        } else if !shouldPreventSleep && hasSleepAssertion {
            releaseSleepAssertion()
        }
    }

    private func releaseSleepAssertion() {
        if hasSleepAssertion {
            IOPMAssertionRelease(sleepAssertionID)
            hasSleepAssertion = false
        }
    }

    func updateDockIcon() {
        guard let settings = settings else { return }
        if settings.dockAlbumIconEnabled, let artwork = artwork, isPlaying {
            NSApplication.shared.applicationIconImage = PaletteExtractor.roundedDockIcon(from: artwork)
        } else if let fallback = defaultDockIcon {
            NSApplication.shared.applicationIconImage = fallback
        }
    }

    // MARK: - Explicit Permission Checks (never gets stuck)

    func testSpotifyPermission() {
        scriptQueue.async { [weak self] in
            let status = Self.checkAppAutomation(bundleID: Self.spotifyID, script: """
            tell application "Spotify" to get player state as string
            """)
            DispatchQueue.main.async {
                self?.spotifyStatus = status
                if status == .connected { self?.pollNow() }
            }
        }
    }

    func testAppleMusicPermission() {
        scriptQueue.async { [weak self] in
            let status = Self.checkAppAutomation(bundleID: Self.musicID, script: """
            tell application "Music" to get player state as string
            """)
            DispatchQueue.main.async {
                self?.appleMusicStatus = status
                if status == .connected { self?.pollNow() }
            }
        }
    }

    private nonisolated static let spotifyID = "com.spotify.client"
    private nonisolated static let musicID = "com.apple.Music"

    private nonisolated static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    static func openPlayer(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private nonisolated static func checkAppAutomation(bundleID: String, script: String) -> AutomationStatus {
        guard isRunning(bundleID) else { return .notRunning }
        var errorDict: NSDictionary?
        let appleScript = NSAppleScript(source: script)
        let result = appleScript?.executeAndReturnError(&errorDict)
        if result != nil { return .connected }
        if let errNum = errorDict?[NSAppleScript.errorNumber] as? Int, errNum == -1743 {
            return .permissionDenied
        }
        return .unknown
    }

    // MARK: - Polling Spotify & Apple Music

    private struct PollResult {
        var track: TrackInfo
        var isPlaying: Bool
        var position: Double
        var sampleTimestamp: CFTimeInterval
        var spotifyStatus: AutomationStatus
        var appleMusicStatus: AutomationStatus
        /// A player is open but did not answer properly this time.
        var hasFailure = false
    }

    /// Players announce play, pause and new songs themselves. Asking is for seeking, and for anything they leave out.
    nonisolated static func pollInterval(isPlaying: Bool, isVisible: Bool) -> CFTimeInterval {
        guard isVisible else { return 5 }
        return isPlaying ? 1 : 2
    }

    private func windowSightChanged() {
        guard WindowVisibility.isAnyWindowVisible else { return }
        if currentTrack.source != .none { playbackPosition = currentPosition }
        pollIfDue()
    }

    private func pollIfDue() {
        let interval = Self.pollInterval(isPlaying: isPlaying, isVisible: WindowVisibility.isAnyWindowVisible)
        // The timer runs once a second and may be a little early.
        guard CACurrentMediaTime() - lastPoll >= interval - 0.3 else { return }
        pollNow()
    }

    /// The player announced a change, so nothing remembered about its song can be trusted.
    private func playerChanged() {
        scriptQueue.async {
            Self.spotifyQuery.known = nil
            Self.musicQuery.known = nil
        }
        // An answer already on its way may be from before the change.
        needsAnotherPoll = pollInFlight
        pollNow()
    }

    func pollNow() {
        guard !pollInFlight else { return }
        pollInFlight = true
        lastPoll = CACurrentMediaTime()
        let generation = controlGeneration
        let current = currentTrack.source
        scriptQueue.async { [weak self] in
            let res = Self.queryPlayers(current: current)
            DispatchQueue.main.async {
                guard let self else { return }
                self.pollInFlight = false
                guard self.controlGeneration == generation else {
                    self.pollNow()
                    return
                }
                self.applyPollResult(res)
                if self.needsAnotherPoll {
                    self.needsAnotherPoll = false
                    self.pollNow()
                }
            }
        }
    }

    // MARK: - Asking a player

    private typealias Candidate = (track: TrackInfo, isPlaying: Bool, position: Double, time: CFTimeInterval)

    /// Every property is a separate message to the player, so the details are only read again for a new song.
    /// Used only on `scriptQueue`.
    private struct PlayerQuery {
        let app: String
        let bundleID: String
        let source: MusicSource
        let idPrefix: String
        let idProperty: String
        let hasArtworkURL: Bool

        var briefScript: NSAppleScript?
        var detailScript: NSAppleScript?
        var known: TrackInfo?
        var knownSince: CFTimeInterval = 0

        static let spotify = PlayerQuery(app: "Spotify", bundleID: MusicMonitor.spotifyID, source: .spotify,
                                         idPrefix: "sp:", idProperty: "id", hasArtworkURL: true)
        static let music = PlayerQuery(app: "Music", bundleID: MusicMonitor.musicID, source: .appleMusic,
                                       idPrefix: "am:", idProperty: "persistent ID", hasArtworkURL: false)

        var isRunning: Bool { MusicMonitor.isRunning(bundleID) }

        var briefSource: String {
            """
            tell application "\(app)"
                set pState to (player state as string)
                if pState is "stopped" then return "STOPPED"
                set tID to \(idProperty) of current track
                return pState & "|||" & tID & "|||" & (player position as string)
            end tell
            """
        }

        var detailSource: String {
            """
            tell application "\(app)"
                set tID to \(idProperty) of current track
                set tDur to duration of current track
                set tArt to \(hasArtworkURL ? "artwork url of current track" : "\"\"")
                return tID & "|||" & (tDur as string) & "|||" & tArt & "|||" & (name of current track) & "|||" & (artist of current track) & "|||" & (album of current track)
            end tell
            """
        }
    }

    private nonisolated(unsafe) static var spotifyQuery = PlayerQuery.spotify
    private nonisolated(unsafe) static var musicQuery = PlayerQuery.music

    /// A song's details can arrive late or change (Spotify switches between audio and video), so they are read again now and then.
    private nonisolated static let detailLifetime: CFTimeInterval = 10

    private nonisolated static func run(_ script: inout NSAppleScript?, source: String) throws -> String {
        var error: NSDictionary?
        let ready = script ?? NSAppleScript(source: source)
        script = ready
        if let text = ready?.executeAndReturnError(&error).stringValue { return text }
        script = nil
        throw ScriptFailure(isPermissionDenied: error?[NSAppleScript.errorNumber] as? Int == -1743)
    }

    private struct ScriptFailure: Error { let isPermissionDenied: Bool }

    private nonisolated static func ask(_ query: inout PlayerQuery) throws -> Candidate? {
        let brief = try run(&query.briefScript, source: query.briefSource)
        // The position is the last thing read, so this is when it was true.
        let time = CACurrentMediaTime()
        guard let state = PlayerReply.state(brief) else { return nil }
        let id = query.idPrefix + state.id
        if let known = query.known, known.id == id, !known.title.isEmpty, time - query.knownSince < detailLifetime {
            return (known, state.isPlaying, state.position, time)
        }
        let details = try run(&query.detailScript, source: query.detailSource)
        guard let track = PlayerReply.track(details, idPrefix: query.idPrefix, source: query.source) else { return nil }
        // The song changed between the two questions, so the position belongs to the old one.
        guard track.id == id else { return (track, state.isPlaying, 0, CACurrentMediaTime()) }
        query.known = track
        query.knownSince = time
        return (track, state.isPlaying, state.position, time)
    }

    private nonisolated static func queryPlayers(current: MusicSource) -> PollResult {
        var hasFailure = false
        func answer(from query: inout PlayerQuery) -> (Candidate?, AutomationStatus) {
            guard query.isRunning else { return (nil, .notRunning) }
            do {
                return (try ask(&query), .connected)
            } catch {
                if (error as? ScriptFailure)?.isPermissionDenied == true { return (nil, .permissionDenied) }
                hasFailure = true
                return (nil, .unknown)
            }
        }

        let (spotifyCandidate, spStatus) = answer(from: &spotifyQuery)
        var musicCandidate: Candidate?
        var amStatus: AutomationStatus = isRunning(musicID) ? .unknown : .notRunning
        if spotifyCandidate?.isPlaying != true { (musicCandidate, amStatus) = answer(from: &musicQuery) }

        // Prefer whichever player is actively playing
        if let sp = spotifyCandidate, sp.1 {
            return PollResult(track: sp.0, isPlaying: true, position: sp.2, sampleTimestamp: sp.3, spotifyStatus: spStatus, appleMusicStatus: amStatus)
        }
        if let am = musicCandidate, am.1 {
            return PollResult(track: am.0, isPlaying: true, position: am.2, sampleTimestamp: am.3, spotifyStatus: spStatus, appleMusicStatus: amStatus)
        }
        // Both are paused: stay with the one on screen, so pausing never swaps the song.
        if let sp = spotifyCandidate, current != .appleMusic || musicCandidate == nil {
            return PollResult(track: sp.0, isPlaying: false, position: sp.2, sampleTimestamp: sp.3, spotifyStatus: spStatus, appleMusicStatus: amStatus)
        }
        if let am = musicCandidate {
            return PollResult(track: am.0, isPlaying: false, position: am.2, sampleTimestamp: am.3, spotifyStatus: spStatus, appleMusicStatus: amStatus)
        }

        return PollResult(track: .placeholder, isPlaying: false, position: 0, sampleTimestamp: CACurrentMediaTime(), spotifyStatus: spStatus, appleMusicStatus: amStatus, hasFailure: hasFailure)
    }

    private func applyPollResult(_ res: PollResult) {
        // Publishing an unchanged value still redraws the whole window, once a second.
        if spotifyStatus != res.spotifyStatus { spotifyStatus = res.spotifyStatus }
        if res.appleMusicStatus != .unknown, appleMusicStatus != res.appleMusicStatus { appleMusicStatus = res.appleMusicStatus }

        // One slow answer from the player must not blank the stage.
        failedPolls = res.hasFailure ? failedPolls + 1 : 0
        if res.hasFailure, currentTrack.source != .none, failedPolls < Self.failedPollsBeforeIdle { return }

        let now = CACurrentMediaTime()
        // Detect new track, metadata hydration (empty -> real title/artist), or Spotify Audio<->Video duration switch
        let trackChanged = (res.track.id != currentTrack.id)
            || (res.track.title != currentTrack.title)
            || (res.track.artist != currentTrack.artist)
            || res.track.album != currentTrack.album
            || res.track.syncKey != currentTrack.syncKey
        let playStateChanged = res.isPlaying != isPlaying

        clock.sample(position: res.position, at: res.sampleTimestamp, playing: res.isPlaying, discontinuity: trackChanged)
        // Moving the lyrics runs their animations, even in a window nobody can see.
        if trackChanged || WindowVisibility.isAnyWindowVisible {
            playbackPosition = clock.position(at: now, duration: res.track.duration)
        }
        if trackChanged {
            currentTrack = res.track
            settings?.selectTrack(res.track)
            loadArtwork(for: res.track)
            onTrackChanged?(res.track)
        }

        if playStateChanged { isPlaying = res.isPlaying }
        if playStateChanged || trackChanged {
            updateKeepAwake()
            updateDockIcon()
        }
    }

    // MARK: - Artwork Loading & Palette Extraction

    private func loadArtwork(for track: TrackInfo) {
        guard track.source != .none else {
            lastArtworkKey = ""
            artworkTask?.cancel()
            show(nil, palette: .default)
            return
        }
        let key = "\(track.id)|\(track.artworkURL ?? "")"
        guard key != lastArtworkKey else { return }
        lastArtworkKey = key
        artworkTask?.cancel()
        artworkTask = Task {
            for delay in [0] + Self.artworkRetryDelays {
                do {
                    if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
                    let image = try await Self.cover(for: track)
                    let colors = await Task.detached(priority: .userInitiated) { image.map { PaletteExtractor.extract(from: $0) } }.value
                    guard !Task.isCancelled else { return }
                    return show(image, palette: colors ?? .default)
                } catch {
                    guard !Task.isCancelled else { return }
                    NSLog("Tunn: the album cover did not load: \(error)")
                    // The last song's cover would be wrong here.
                    if artwork != nil { show(nil, palette: .default) }
                }
            }
        }
    }

    private func show(_ image: NSImage?, palette: AlbumPalette) {
        withAnimation(.easeInOut(duration: 0.9)) {
            artwork = image
            self.palette = palette
        }
        updateDockIcon()
    }

    /// Returns nil if there is no cover to find. Throws if it is worth trying again.
    private static func cover(for track: TrackInfo) async throws -> NSImage? {
        var address = track.artworkURL.flatMap(URL.init(string:))
        if address == nil, let search = searchURL("\(track.artist) \(track.title)", limit: 10) {
            let (data, _) = try await URLSession.shared.data(from: search)
            address = catalogArtwork(in: data, title: track.title, artist: track.artist)
        }
        guard let address else { return nil }
        let (data, response) = try await URLSession.shared.data(from: address)
        if let status = (response as? HTTPURLResponse)?.statusCode, status >= 500 || status == 429 { throw URLError(.badServerResponse) }
        return NSImage(data: data)
    }

    static func searchURL(_ text: String, limit: Int) -> URL? {
        var parts = URLComponents(string: "https://itunes.apple.com/search")
        parts?.queryItems = [URLQueryItem(name: "term", value: text), URLQueryItem(name: "entity", value: "song"), URLQueryItem(name: "limit", value: String(limit))]
        // A plain + would be read as a space.
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        return parts?.url
    }

    /// The cover of the first result that really is this song. A wrong cover is worse than none.
    static func catalogArtwork(in data: Data, title: String, artist: String) -> URL? {
        struct Reply: Decodable {
            struct Song: Decodable { let trackName: String?; let artistName: String?; let artworkUrl100: String? }
            let results: [Song]
        }
        func matches(_ first: String, _ second: String?) -> Bool {
            let a = LyricsService.normalizeForMatch(first), b = LyricsService.normalizeForMatch(second ?? "")
            return !a.isEmpty && !b.isEmpty && (a == b || " \(a) ".contains(" \(b) ") || " \(b) ".contains(" \(a) "))
        }
        let songs = (try? JSONDecoder().decode(Reply.self, from: data))?.results ?? []
        let match = songs.first { matches(title, $0.trackName) && matches(artist, $0.artistName) }
        return match?.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "600x600bb")) }
    }

    // MARK: - Playback Controls

    /// The player on screen, or an open one while nothing is playing. A closed player is never started by a stray key.
    private var controlledApp: String? {
        switch currentTrack.source {
        case .spotify: return "Spotify"
        case .appleMusic: return "Music"
        case .none:
            return Self.isRunning(Self.spotifyID) ? "Spotify" : Self.isRunning(Self.musicID) ? "Music" : nil
        }
    }

    func togglePlayPause() { control("playpause") }
    func nextTrack() { control("next track") }
    func previousTrack() { control("previous track") }

    private func control(_ command: String) {
        guard let app = controlledApp else { return }
        runControlScript("tell application \"\(app)\" to \(command)")
    }

    func seek(to seconds: Double) {
        guard currentTrack.source != .none else { return }
        let clamped = max(0, min(currentTrack.duration, seconds))
        clock.sample(position: clamped, at: CACurrentMediaTime(), playing: isPlaying, discontinuity: true)
        playbackPosition = clamped
        control("set player position to \(clamped)")
    }

    /// Moves within the song, for the arrow keys.
    func skip(by seconds: Double) {
        guard currentTrack.source != .none, currentTrack.duration > 0 else { return }
        // Going past the end would start the next song without the player's own transition.
        seek(to: min(currentTrack.duration - 1, currentPosition + seconds))
    }

    /// Changes the player's own volume, not the Mac's.
    func changeVolume(by points: Int) {
        guard currentTrack.source != .none else { return }
        let target = currentTrack.source == .appleMusic ? "Music" : "Spotify"
        runControlScript("""
            tell application "\(target)"
                set level to (sound volume) + (\(points))
                if level > 100 then set level to 100
                if level < 0 then set level to 0
                set sound volume to level
            end tell
            """)
    }

    private func runControlScript(_ source: String) {
        controlGeneration += 1
        scriptQueue.async { [weak self] in
            var err: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&err)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self?.pollNow()
            }
        }
    }

    // MARK: - Built-in Catalogue Search

    func searchCatalog(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            catalogResults = []
            return
        }
        isSearchingCatalog = true
        Task {
            defer { isSearchingCatalog = false }
            guard let url = Self.searchURL(trimmed, limit: 12) else { return }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let results = json["results"] as? [[String: Any]] {
                    self.catalogResults = results.compactMap { item in
                        guard let id = item["trackId"] as? Int,
                              let title = item["trackName"] as? String,
                              let artist = item["artistName"] as? String else { return nil }
                        let album = item["collectionName"] as? String ?? ""
                        let artStr = (item["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100bb", with: "300x300bb")
                        let viewStr = item["trackViewUrl"] as? String
                        return CatalogTrack(
                            id: id,
                            title: title,
                            artist: artist,
                            album: album,
                            artworkURL: artStr.flatMap(URL.init(string:)),
                            trackViewURL: viewStr.flatMap(URL.init(string:))
                        )
                    }
                }
            } catch {}
        }
    }

    func openInSpotify(_ track: CatalogTrack) {
        let q = "\(track.title) \(track.artist)"
        if let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let url = URL(string: "spotify:search:\(encoded)") {
            NSWorkspace.shared.open(url)
        }
    }

    func openInAppleMusic(_ track: CatalogTrack) {
        if let url = track.trackViewURL {
            NSWorkspace.shared.open(url)
        }
    }
}
