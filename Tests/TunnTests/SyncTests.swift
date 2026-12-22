import Testing
import Foundation
@testable import Tunn

@Test func clockAnchors() {
    var clock = PlaybackClock()
    clock.sample(position: 10, at: 20, playing: true, discontinuity: true)
    #expect(clock.position(at: 20.25, duration: 200) == 10.25)
    clock.sample(position: 10.45, at: 20.5, playing: true, discontinuity: false)
    #expect(abs(clock.position(at: 21, duration: 200) - 11) < 0.02)
    clock.sample(position: 55, at: 22, playing: false, discontinuity: false)
    #expect(clock.position(at: 50, duration: 200) == 55)
    clock.sample(position: 2, at: 51, playing: true, discontinuity: false)
    #expect(clock.position(at: 52, duration: 200) == 3)
    clock.sample(position: 199, at: 53, playing: true, discontinuity: false)
    #expect(clock.position(at: 55, duration: 200) == 200)
}

private func track(_ id: String = "sp:test", duration: Double = 180) -> TrackInfo {
    TrackInfo(id: id, title: "North Wind", artist: "Example Artist", album: "Demo",
              duration: duration, artworkURL: nil, source: .spotify)
}

@Test @MainActor func restsRepeatsAndLineTiming() {
    let cues = LyricsService.parseLRC("""
        [00:02.00][00:20.00]First line
        [00:04.00]
        [00:15.00]Return
        [00:25.00]
        [03:02.00]Invalid
        """, totalDuration: 180)
    #expect(cues.lines.count == 3)
    #expect(!cues.isEnhanced)
    #expect(cues.lines[0].words.map(\.startTime) == [2, 2])
    #expect(cues.activeIndex(at: 1.99) == nil)
    #expect(cues.activeIndex(at: 2) == 0)
    #expect(cues.activeIndex(at: 4) == nil)
    #expect(cues.activeIndex(at: 16) == 1)
    #expect(cues.activeIndex(at: 20) == 2)
    #expect(cues.activeIndex(at: 25) == nil)
}

@Test @MainActor func wordOffset() {
    let cues = LyricsService.parseLRC("[offset:+250]\n[00:02.00]<00:02.000>One <00:02.500>two", totalDuration: 20)
    #expect(cues.isEnhanced)
    #expect(cues.lines.first?.startTime == 1.75)
    #expect(cues.lines.first?.words.map(\.startTime) == [1.75, 2.25])
    let late = LyricsService.parseLRC("[offset:-250]\n[00:01.5]Late", totalDuration: 20)
    #expect(late.lines.first?.startTime == 1.75)
}

@Test @MainActor func lyricsfileAndFallback() {
    func record(yaml: String?, duration: Double = 180, title: String = "North Wind", raw: String? = "[00:05.00]Line") -> LyricsService.LRCLIBRecord {
        .init(syncedLyrics: raw, lyricsfile: yaml, hasWordSync: true, duration: duration,
              trackName: title, artistName: "Example Artist", albumName: "Demo")
    }
    let yaml = """
    version: '1.0'
    lines:
      - text: First line
        start_ms: 1400
        end_ms: 3100
        words:
          - text: 'First '
            start_ms: 1400
          - text: line
            start_ms: 2000
    """
    let timeline = LyricsService.timeline(record(yaml: yaml), for: track())
    #expect(timeline?.isEnhanced == true)
    #expect(timeline?.lines.first?.words.map(\.startTime) == [1.4, 2])
    #expect(timeline?.activeIndex(at: 3.1) == nil)
    #expect(LyricsService.timeline(record(yaml: "invalid"), for: track())?.lines.first?.startTime == 5)
    #expect(LyricsService.timeline(record(yaml: nil, duration: 155), for: track()) == nil)
    #expect(LyricsService.timeline(record(yaml: nil, title: "North Wind (Live)"), for: track()) == nil)
    #expect(LyricsService.timeline(record(yaml: nil, raw: nil), for: track()) == nil)
}

@Test @MainActor func perTrackCorrections() throws {
    let name = "TunnTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let settings = AppSettings(syncDefaults: store)
    settings.selectTrack(track())
    settings.lyricsOffsetSeconds = 0.4
    settings.selectTrack(track(duration: 200))
    #expect(settings.lyricsOffsetSeconds == 0)
    let next = AppSettings(syncDefaults: store)
    next.selectTrack(track())
    #expect(next.lyricsOffsetSeconds == 0.4)
}

// Optional integration checks. Local fixtures stay under .build and out of source control.
private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".build")

@Test(.enabled(if: FileManager.default.fileExists(atPath: fixtures.appendingPathComponent("sample.json").path)))
@MainActor func providerResponse() throws {
    let data = try Data(contentsOf: fixtures.appendingPathComponent("sample.json"))
    let record = try JSONDecoder().decode(LyricsService.LRCLIBRecord.self, from: data)
    let song = TrackInfo(id: "demo", title: "Yellow", artist: "Coldplay", album: "Parachutes",
                         duration: 266, artworkURL: nil, source: .spotify)
    let lyrics = try #require(LyricsService.timeline(record, for: song))
    #expect(lyrics.isEnhanced)
    #expect(lyrics.lines.count > 20)
    #expect(lyrics.lines.first?.words.first?.startTime == 33.37)
}

@Test(.enabled(if: FileManager.default.fileExists(atPath: fixtures.appendingPathComponent("live-check").path)))
@MainActor func liveLookup() async throws {
    let service = LyricsService(cacheRoot: fixtures.appendingPathComponent("live-cache"))
    let samples: [(String,String,String,Double)] = [
        ("Do Gallan - Let's Talk","Garry Sandhu","Do Gallan (Let's Talk)",251),
        ("Sajjan Raazi","Satinder Sartaaj","Hazaarey Wala Munda",332),
        ("Sajjan Raazi","Satinder Sartaaj","Hazaarey Wala Munda",341)
    ]
    for (title, artist, album, duration) in samples {
        let song = TrackInfo(id: "check", title: title, artist: artist, album: album, duration: duration, artworkURL: nil, source: .spotify)
        service.fetchLyrics(for: song, refresh: true)
        for _ in 0..<350 {
            if !service.isLoading { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        print("Provider check", duration, service.statusMessage)
        if duration == 341 {
            #expect(service.statusMessage.contains("approximate"))
        }
        #expect(!service.lines.isEmpty)
    }
}

@Test func bilingualTimestampsPreferFirstSungLine() {
    let result = LyricsService.parseLRC("""
    [00:02.00]
    [00:02.00]Original one
    [00:02.000]Translation one
    [00:04.00]Original two
    [00:04.00]Translation two
    [00:04.00]
    [00:07.00]
    [00:10.00]English only
    """, totalDuration: 15)
    #expect(result.lines.map(\.text) == ["Original one", "Original two", "English only"])
    #expect(result.lines.map(\.endTime) == [4, 7, 15])
    #expect(result.activeIndex(at: 9) == nil)

    let yaml = """
    lines:
      - text: Original
        start_ms: 1000
        words:
          - text: Original
            start_ms: 1000
      - text: Translation
        start_ms: 1000
      - text: Next
        start_ms: 2000
    """
    let record = LyricsService.LRCLIBRecord(syncedLyrics: nil, lyricsfile: yaml, hasWordSync: true,
        duration: 180, trackName: "North Wind", artistName: "Example Artist", albumName: "Demo")
    let timed = LyricsService.timeline(record, for: track())
    #expect(timed?.lines.map(\.text) == ["Original", "Next"])
    #expect(timed?.lines.first?.endTime == 2)
}

// Optional regression check using the provider responses for the reported song.
@Test(.enabled(if: FileManager.default.fileExists(atPath: fixtures.appendingPathComponent("raid.json").path)))
func raidProviderResults() throws {
    let title = #"Sanu Ek Pal Chain (From "Raid")"#
    let song = TrackInfo(id: "test", title: title, artist: "Rahat Fateh Ali Khan",
                         album: title, duration: 210, artworkURL: nil, source: .spotify)
    let records = try JSONDecoder().decode([LyricsService.LRCLIBRecord].self,
        from: Data(contentsOf: fixtures.appendingPathComponent("raid.json")))
    let record = try #require(records.first { $0.syncedLyrics?.contains("Without you, my beloved") == true })
    let timeline = try #require(LyricsService.timeline(record, for: song))
    let index = try #require(timeline.activeIndex(at: 34.6))
    #expect(timeline.lines[index].text.lowercased().contains("tere"))
    #expect(!timeline.lines.contains { $0.text.lowercased().contains("without you, my beloved") })
}

@Test func kineticVisualWordTiming() {
    // 1. Line-level LRC preserves identical LyricsService word timestamps, while visualWords creates
    //    deterministic, monotonically increasing word windows for smooth 60fps word highlighting.
    let lineLRC = LyricsService.parseLRC("""
    [00:10.00]Tere naal pyaar jatta taan
    [00:14.00]Next line
    """, totalDuration: 30)
    let firstLine = lineLRC.lines[0]
    #expect(firstLine.words.map(\.startTime) == [10, 10, 10, 10, 10])
    let visualA = KineticWordTiming.visualWords(for: firstLine)
    let visualB = KineticWordTiming.visualWords(for: firstLine)
    #expect(visualA.map(\.id) == visualB.map(\.id))
    #expect(visualA.count == 5)
    #expect(visualA.first?.startTime == 10.0)
    for i in 1..<visualA.count {
        #expect(visualA[i].startTime > visualA[i - 1].startTime)
        #expect(visualA[i].endTime <= firstLine.endTime + 0.001)
    }

    // 2. Native word-level timing (Enhanced LRC / lyricsfile) passes through verbatim.
    let enhanced = LyricsService.parseLRC("[00:02.00]<00:02.000>One <00:02.600>two <00:03.200>three", totalDuration: 10)
    let enhancedVisual = KineticWordTiming.visualWords(for: enhanced.lines[0])
    #expect(enhancedVisual.map(\.startTime) == [2.0, 2.6, 3.2])
}

@Test @MainActor func coversMustBelongToTheSong() throws {
    let query = try #require(MusicMonitor.searchURL("Simon & Garfunkel + Friends", limit: 10)?.absoluteString)
    #expect(query.contains("Simon%20%26%20Garfunkel%20%2B%20Friends&entity=song"))
    let reply = Data(#"""
        {"results":[{"trackName":"Yellow Submarine","artistName":"The Beatles","artworkUrl100":"https://a.test/1/100x100bb.jpg"},
                    {"trackName":"Yellow (Remastered)","artistName":"Coldplay","artworkUrl100":"https://a.test/2/100x100bb.jpg"}]}
        """#.utf8)
    #expect(MusicMonitor.catalogArtwork(in: reply, title: "Yellow", artist: "Coldplay")?.absoluteString == "https://a.test/2/600x600bb.jpg")
    #expect(MusicMonitor.catalogArtwork(in: reply, title: "Clocks", artist: "Coldplay") == nil)
    #expect(MusicMonitor.catalogArtwork(in: Data("oops".utf8), title: "Yellow", artist: "Coldplay") == nil)
}
