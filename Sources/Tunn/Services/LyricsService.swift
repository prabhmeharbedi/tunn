import Foundation
import SwiftUI
import Yams
import CryptoKit

@MainActor
final class LyricsService: ObservableObject {
    @Published var lines: [LyricLine] = []
    @Published var isLoading: Bool = false
    @Published var statusMessage: String = "Play a song to load synced lyrics"
    @Published var hasWordLevelSync: Bool = false

    struct Timeline {
        let lines: [LyricLine]
        let isEnhanced: Bool

        func activeIndex(at time: Double) -> Int? {
            guard let index = lines.lastIndex(where: { $0.startTime <= time }),
                  time < lines[index].endTime else { return nil }
            return index
        }
    }

    private var memoryCache: [String: Timeline] = [:]
    private var currentFetchTask: Task<Void, Never>?
    private let cacheDir: URL
    /// Seconds between attempts while the lyrics service cannot be reached, such as just after the Mac wakes.
    private static let retryDelays = [4.0, 10, 30, 60, 60]

    init(cacheRoot: URL? = nil) {
        let base = cacheRoot ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cacheDir = base.appendingPathComponent("Tunn/LyricsCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    func fetchLyrics(for track: TrackInfo, refresh: Bool = false) {
        currentFetchTask?.cancel()
        isLoading = false
        if !refresh {
            lines = []
            hasWordLevelSync = false
        }
        guard track.source != .none, !track.title.isEmpty, track.duration > 0 else {
            statusMessage = "Waiting for track information"
            return
        }
        // Version 6 cached guessed timestamps and shifts. Cache only the original record now.
        let signature = [track.syncKey, track.artist, track.title, track.album].joined(separator: "|")
        let digest = SHA256.hash(data: Data(signature.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = cacheDir.appendingPathComponent("v7_" + digest + ".json")
        if !refresh {
            if let cached = memoryCache[digest] {
                show(cached)
                return
            }
        }
        isLoading = true
        statusMessage = "Fetching lyrics…"
        currentFetchTask = Task {
            if !refresh, let data = try? Data(contentsOf: file),
               let record = try? JSONDecoder().decode(LRCLIBRecord.self, from: data),
               let timeline = await Self.decode(record, for: track) {
                guard !Task.isCancelled else { return }
                isLoading = false
                memoryCache[digest] = timeline
                show(timeline)
                return
            }
            guard !Task.isCancelled else { return }
            var match = await queryLRCLIB(track: track)
            for delay in Self.retryDelays {
                guard !Task.isCancelled, case .failed(let reason) = match else { break }
                isLoading = false
                statusMessage = reason + ". Trying again…"
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                match = await queryLRCLIB(track: track)
            }
            guard !Task.isCancelled else { return }
            isLoading = false
            switch match {
            case .unavailable(let reason), .failed(let reason):
                statusMessage = reason
                return
            case .different(let timeline):
                show(timeline)
                statusMessage = "Closest recording · approximate timing"
            case .matched(let record, let timeline):
                try? JSONEncoder().encode(record).write(to: file, options: .atomic)
                memoryCache[digest] = timeline
                show(timeline)
            }
        }
    }

    private func show(_ timeline: Timeline) {
        lines = timeline.lines
        hasWordLevelSync = timeline.isEnhanced
        statusMessage = timeline.isEnhanced ? "Word timestamps · LRCLIB" : "Line timestamps · LRCLIB"
    }

    func activeLineIndex(at time: Double) -> Int? {
        Timeline(lines: lines, isEnhanced: hasWordLevelSync).activeIndex(at: time)
    }

    // MARK: - LRCLIB API (exact /api/get + fuzzy /api/search fallback)

    struct LRCLIBRecord: Codable {
        let syncedLyrics: String?
        let lyricsfile: String?
        let hasWordSync: Bool?
        let duration: Double?
        let trackName: String?
        let artistName: String?
        let albumName: String?
    }

    // YAML decoding for long songs must not stall the main display clock.
    private nonisolated static func decode(_ record: LRCLIBRecord, for track: TrackInfo) async -> Timeline? {
        timeline(record, for: track)
    }

    nonisolated static func timeline(_ record: LRCLIBRecord, for track: TrackInfo) -> Timeline? {
        guard matchScore(record, for: track) != nil else { return nil }
        if record.hasWordSync == true, let yaml = record.lyricsfile,
           let timed = LyricsFile.timeline(yaml, duration: track.duration) {
            return timed
        }
        guard let raw = record.syncedLyrics else { return nil }
        let parsed = parseLRC(raw, totalDuration: track.duration)
        return parsed.lines.isEmpty ? nil : parsed
    }

    private static let busy = "The lyrics service is busy"

    private enum Lookup {
        case matched(LRCLIBRecord, Timeline)
        case different(Timeline)
        case unavailable(String)
        /// Worth trying again: the service could not be reached.
        case failed(String)
    }

    private func queryLRCLIB(track: TrackInfo) async -> Lookup {
        let cancelled = Lookup.unavailable("Lookup cancelled")
        var failure: String?
        func request(_ url: URL) async -> Data? {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            req.setValue("Tunn/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse else { return nil }
                if http.statusCode == 404 { return nil }
                guard http.statusCode == 200 else {
                    failure = http.statusCode == 429 ? Self.busy : "The lyrics service has a problem"
                    return nil
                }
                return data
            } catch {
                failure = "The lyrics service cannot be reached"
                return nil
            }
        }

        // 1. Try exact endpoint /api/get
        var getComp = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title)
        ]
        if !track.album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: track.album))
        }
        if track.duration > 1 {
            items.append(URLQueryItem(name: "duration", value: String(Int(round(track.duration)))))
        }
        getComp?.queryItems = items

        if let url = getComp?.url, let data = await request(url),
           let rec = try? JSONDecoder().decode(LRCLIBRecord.self, from: data),
           let timed = await Self.decode(rec, for: track) {
            return .matched(rec, timed)
        }
        guard !Task.isCancelled else { return cancelled }
        if failure == Self.busy { return .failed(Self.busy) }
        failure = nil

        // 2. Query /api/search with both structured and full-text queries, then rank strictly by title+artist+album+duration score
        let cleanTitle = Self.stripTrackNoise(track.title)
        var querySets: [[URLQueryItem]] = [
            [
                URLQueryItem(name: "track_name", value: cleanTitle),
                URLQueryItem(name: "artist_name", value: track.artist)
            ],
            [
                URLQueryItem(name: "q", value: "\(track.artist) \(cleanTitle)")
            ]
        ]

        if let split = cleanTitle.range(of: " - ") {
            querySets.append([
                URLQueryItem(name: "track_name", value: String(cleanTitle[..<split.lowerBound])),
                URLQueryItem(name: "artist_name", value: track.artist)
            ])
        }

        var alternatives: [LRCLIBRecord] = []
        for items in querySets {
            guard !Task.isCancelled else { return cancelled }
            var search = URLComponents(string: "https://lrclib.net/api/search")
            search?.queryItems = items
            guard let url = search?.url, let data = await request(url) else {
                if failure == Self.busy { break }
                continue
            }
            guard let list = try? JSONDecoder().decode([LRCLIBRecord].self, from: data) else {
                return .unavailable("Unrecognized lyrics response")
            }
            let ranked = list.compactMap { record -> (LRCLIBRecord, Double)? in
                guard let score = Self.matchScore(record, for: track) else { return nil }
                return (record, score + (record.hasWordSync == true ? 5 : 0))
            }.sorted { $0.1 > $1.1 }
            for (record, _) in ranked {
                if let timed = await Self.decode(record, for: track) { return .matched(record, timed) }
            }
            alternatives += list
        }
        // Automatically use the closest timed edition without caching it as an exact match.
        let nearby = alternatives.compactMap { record -> (LRCLIBRecord, Double)? in
            guard let length = record.duration, length > 0, abs(length - track.duration) > 2,
                  abs(length - track.duration) <= min(60, track.duration * 0.25) else { return nil }
            return (record, length)
        }.sorted { abs($0.1 - track.duration) < abs($1.1 - track.duration) }
        for (record, duration) in nearby {
            let other = TrackInfo(id: track.id, title: track.title, artist: track.artist,
                                  album: track.album, duration: duration, artworkURL: nil, source: track.source)
            if let timed = await Self.decode(record, for: other) { return .different(timed) }
        }
        if let failure { return .failed(failure) }
        return .unavailable("No synced lyrics for this recording yet")
    }

    nonisolated static func normalizeForMatch(_ str: String) -> String {
        let stripped = stripTrackNoise(str).lowercased()
        let allowed = stripped.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(allowed)
            .split(separator: " ")
            .joined(separator: " ")
    }

    private nonisolated static func compactAlphaNum(_ str: String) -> String {
        str.replacingOccurrences(of: " ", with: "")
    }

    /// Splits a multi-artist credit ("Karan Aujla, Ikky & Badshah") into normalized individual artist names.
    /// Keeps full multi-word names intact ("Jerry Lee Lewis" stays ["jerry lee lewis"], never ["jerry", "lee", "lewis"]).
    private nonisolated static func splitArtists(_ raw: String) -> [String] {
        let sepRegex = try? NSRegularExpression(
            pattern: #"\s*(?:,|&|;|/|×|\bfeat\.?\b|\bft\.?\b|\bwith\b|\band\b|\bx\b)\s*"#,
            options: [.caseInsensitive]
        )
        let ns = raw as NSString
        var pieces: [String] = []
        if let regex = sepRegex {
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            var cursor = 0
            for m in matches {
                if m.range.location > cursor {
                    pieces.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
                }
                cursor = m.range.upperBound
            }
            if cursor < ns.length {
                pieces.append(ns.substring(from: cursor))
            }
        } else {
            pieces = [raw]
        }
        return pieces
            .map { normalizeForMatch($0) }
            .filter { !$0.isEmpty }
    }

    /// Strict composite match scorer — returns nil for false positives like "Jerry Lee Lewis - When My Blue Moon Turns To Gold Again" for "JERRY - Gold".
    private nonisolated static func matchScore(_ rec: LRCLIBRecord, for track: TrackInfo) -> Double? {
        guard let duration = rec.duration, duration > 0, track.duration > 0 else { return nil }
        let durDiff = abs(duration - track.duration)
        guard durDiff <= 2.0 else { return nil }

        // 1. Strict Title Verification (NO loose single-word substring match!)
        let targetTitle = normalizeForMatch(track.title)
        let candTitle = normalizeForMatch(rec.trackName ?? "")
        guard !targetTitle.isEmpty, !candTitle.isEmpty else { return nil }

        let versions: Set<Substring> = ["live", "remix", "acoustic", "edit", "instrumental", "slowed", "karaoke"]
        guard versions.intersection(targetTitle.split(separator: " ")) == versions.intersection(candTitle.split(separator: " ")) else { return nil }

        let titleScore: Double
        if candTitle == targetTitle || compactAlphaNum(candTitle) == compactAlphaNum(targetTitle) {
            titleScore = 100.0
        } else {
            let tTokens = Set(targetTitle.split(separator: " "))
            let cTokens = Set(candTitle.split(separator: " "))
            let unionCount = max(1, tTokens.union(cTokens).count)
            let interCount = tTokens.intersection(cTokens).count
            let jaccard = Double(interCount) / Double(unionCount)
            // Require very high token overlap (>= 0.75) so "When My Blue Moon Turns To Gold Again" (0.125) NEVER matches "Gold"
            guard jaccard >= 0.75 else { return nil }
            titleScore = 70.0 * jaccard
        }

        // 2. Strict Artist Verification (split multi-artist lists; NEVER match "Jerry Lee Lewis" to "JERRY"!)
        let targetArtistFull = normalizeForMatch(track.artist)
        let candArtistFull = normalizeForMatch(rec.artistName ?? "")
        guard !targetArtistFull.isEmpty, !candArtistFull.isEmpty else { return nil }

        let targetArtists = splitArtists(track.artist)
        let candArtists = splitArtists(rec.artistName ?? "")
        let targetCompact = Set(targetArtists.map(compactAlphaNum))
        let candCompact = Set(candArtists.map(compactAlphaNum))

        let artistScore: Double
        if candArtistFull == targetArtistFull || compactAlphaNum(candArtistFull) == compactAlphaNum(targetArtistFull) {
            artistScore = 100.0
        } else if !targetCompact.intersection(candCompact).isEmpty {
            // Exact match of at least one full artist name inside a collab credit (e.g. "JERRY" in "JERRY, Ikky")
            artistScore = 88.0
        } else {
            return nil
        }

        // 3. Album bonus
        var albumScore: Double = 0
        let targetAlbum = normalizeForMatch(track.album)
        let candAlbum = normalizeForMatch(rec.albumName ?? "")
        if !targetAlbum.isEmpty && !candAlbum.isEmpty && (candAlbum == targetAlbum || compactAlphaNum(candAlbum) == compactAlphaNum(targetAlbum)) {
            albumScore = 25.0
        }

        let durScore = 35.0 - durDiff * 2.0
        return titleScore + artistScore + albumScore + durScore
    }

    private nonisolated static func stripTrackNoise(_ title: String) -> String {
        let patterns = [
            #"\s*\(.*?(feat\b|ft\b|with\b|remaster|deluxe|from\b|bonus|explicit|clean).*?\)"#,
            #"\s*\[.*?(feat\b|ft\b|with\b|remaster|deluxe|from\b|bonus|explicit|clean).*?\]"#,
            #"\s*-\s*(Remastered|Single Version|Bonus Track|From\s+).*$"#
        ]
        var cleaned = title.replacingOccurrences(of: #"(?i)\s*[-–—]\s*title track$"#, with: "", options: .regularExpression)
        for p in patterns {
            if let regex = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) {
                cleaned = regex.stringByReplacingMatches(
                    in: cleaned,
                    range: NSRange(cleaned.startIndex..., in: cleaned),
                    withTemplate: ""
                )
            }
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - LRC & Enhanced LRC

    nonisolated static func parseLRC(_ raw: String, totalDuration: Double) -> Timeline {
        let offsetPattern = try! NSRegularExpression(pattern: #"(?i)\[offset:\s*([+-]?\d+)\s*\]"#)
        let offset = offsetPattern.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw))
            .flatMap { Double((raw as NSString).substring(with: $0.range(at: 1))) }.map { $0 / 1000 } ?? 0
        let lineRegex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]"#)
        let wordRegex = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?>([^<]*)"#)

        // Bilingual LRC commonly places a translation immediately after the sung
        // line at the same timestamp. Resolve ties before computing line ends.
        var cues: [Double: String] = [:]
        var detectedEnhanced = false

        for rawLine in raw.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let ns = trimmed as NSString
            let matches = lineRegex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }

            let lastEnd = matches.last!.range.upperBound
            let body = ns.substring(from: lastEnd).trimmingCharacters(in: .whitespaces)
            // A timestamp without text ends the preceding line.

            for m in matches {
                let t = parseTimestamp(ns: ns, match: m)
                if cues[t]?.isEmpty != false { cues[t] = body }
            }
        }

        let rawEntries = cues.map { (time: $0.key - offset, body: $0.value) }
            .sorted { $0.time < $1.time }

        var built: [LyricLine] = []
        for (idx, entry) in rawEntries.enumerated() {
            let start = entry.time
            guard !entry.body.isEmpty, start < totalDuration else { continue }
            let next = idx + 1 < rawEntries.count ? rawEntries[idx + 1].time : totalDuration
            let end = min(totalDuration, next, start + 10)
            guard end > max(0, start) else { continue }

            let bodyNS = entry.body as NSString
            let wMatches = wordRegex.matches(in: entry.body, range: NSRange(location: 0, length: bodyNS.length))

            let words: [LyricWord]
            let cleanText: String

            if !wMatches.isEmpty {

                var parsedWords: [LyricWord] = []
                let prefix = bodyNS.substring(to: wMatches[0].range.location).trimmingCharacters(in: .whitespaces)
                if !prefix.isEmpty {
                    let first = parseTimestamp(ns: bodyNS, match: wMatches[0]) - offset
                    parsedWords.append(LyricWord(text: prefix, startTime: start, endTime: max(start, first)))
                }
                for (wIdx, wm) in wMatches.enumerated() {
                    let wt = parseTimestamp(ns: bodyNS, match: wm) - offset
                    let txt = bodyNS.substring(with: wm.range(at: 4)).trimmingCharacters(in: .whitespaces)
                    guard !txt.isEmpty else { continue }
                    let wEnd = (wIdx + 1 < wMatches.count) ? parseTimestamp(ns: bodyNS, match: wMatches[wIdx + 1]) - offset : end
                    guard wt >= start, wt < end, wEnd > wt else { continue }
                    parsedWords.append(LyricWord(text: txt, startTime: wt, endTime: min(end, wEnd)))
                    detectedEnhanced = true
                }
                guard !parsedWords.isEmpty else { continue }
                words = parsedWords
                cleanText = parsedWords.map(\.text).joined(separator: " ")
            } else {
                cleanText = entry.body
                words = lineWords(text: cleanText, start: start, end: end)
            }

            built.append(LyricLine(id: idx, startTime: start, endTime: end, text: cleanText, words: words))
        }

        return Timeline(lines: built, isEnhanced: detectedEnhanced)
    }

    private nonisolated static func parseTimestamp(ns: NSString, match: NSTextCheckingResult) -> Double {
        let mins = Double(ns.substring(with: match.range(at: 1))) ?? 0
        let secs = Double(ns.substring(with: match.range(at: 2))) ?? 0
        var frac = 0.0
        if match.range(at: 3).location != NSNotFound {
            let fracStr = ns.substring(with: match.range(at: 3))
            let scale = pow(10.0, Double(fracStr.count))
            frac = (Double(fracStr) ?? 0) / scale
        }
        return mins * 60.0 + secs + frac
    }

    // Keep word wrapping and styles, but highlight the entire line together without invented timing.
    nonisolated static func lineWords(text: String, start: Double, end: Double) -> [LyricWord] {
        text.split(separator: " ").map { LyricWord(text: String($0), startTime: start, endTime: end) }
    }
}

private struct LyricsFile: Decodable {
    struct Word: Decodable {
        let text: String
        let start_ms: Int
        let end_ms: Int?
    }
    struct Line: Decodable {
        let text: String
        let start_ms: Int
        let end_ms: Int?
        let words: [Word]?
    }
    let lines: [Line]

    nonisolated static func timeline(_ yaml: String, duration: Double) -> LyricsService.Timeline? {
        guard let file = try? YAMLDecoder().decode(Self.self, from: yaml) else { return nil }
        var primary: [Int: Line] = [:]
        for line in file.lines where primary[line.start_ms]?.text.isEmpty != false {
            primary[line.start_ms] = line
        }
        let lines = primary.values.sorted { $0.start_ms < $1.start_ms }
        var result: [LyricLine] = []
        var timed = false
        for (i, line) in lines.enumerated() {
            let start = Double(line.start_ms) / 1000
            let next = i+1 < lines.count ? Double(lines[i+1].start_ms) / 1000 : duration
            let end = min(duration, line.end_ms.map { Double($0) / 1000 } ?? min(next, start + 10))
            guard !line.text.isEmpty, start >= 0, start < end else { continue }
            let cues = line.words ?? []
            var words: [LyricWord] = []
            for (j, cue) in cues.enumerated() {
                let text = cue.text.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                let t = Double(cue.start_ms) / 1000
                let nextWord = j+1 < cues.count ? Double(cues[j+1].start_ms) / 1000 : end
                let until = min(end, cue.end_ms.map { Double($0) / 1000 } ?? nextWord)
                guard t >= start, t < until else { return nil }
                words.append(LyricWord(text: text, startTime: t, endTime: until))
            }
            if words.isEmpty {
                words = LyricsService.lineWords(text: line.text, start: start, end: end)
            } else {
                timed = true
            }
            result.append(LyricLine(id: i, startTime: start, endTime: end, text: line.text, words: words))
        }
        return timed ? LyricsService.Timeline(lines: result, isEnhanced: true) : nil
    }
}
