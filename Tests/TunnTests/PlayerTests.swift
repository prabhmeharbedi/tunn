import Testing
@testable import Tunn

@Test func readsWhatThePlayersSay() throws {
    let state = try #require(PlayerReply.state("playing|||spotify:track:1|||12,5"))
    #expect(state.isPlaying && state.id == "spotify:track:1" && state.position == 12.5)
    #expect(PlayerReply.state("STOPPED") == nil)

    let song = try #require(PlayerReply.track("1|||215000|||https://example.com/a.jpg|||North Wind|||Artist|||Album", idPrefix: "sp:", source: .spotify))
    #expect(song.id == "sp:1" && song.title == "North Wind" && song.artist == "Artist" && song.album == "Album")
    #expect(song.duration == 215 && song.artworkURL == "https://example.com/a.jpg")

    let long = try #require(PlayerReply.track("A|||1800,5||||||Long Mix|||Artist|||Album", idPrefix: "am:", source: .appleMusic))
    #expect(long.duration == 1800.5 && long.artworkURL == nil)
    #expect(PlayerReply.track("1|||0|||||| |||Artist|||Album", idPrefix: "sp:", source: .spotify) == nil)
}

@Test func asksLessOftenWhenNobodyIsWatching() {
    let watching = MusicMonitor.pollInterval(isPlaying: true, isVisible: true)
    #expect(watching == 1)
    #expect(MusicMonitor.pollInterval(isPlaying: false, isVisible: true) > watching)
    #expect(MusicMonitor.pollInterval(isPlaying: true, isVisible: false) >= 5)
}
