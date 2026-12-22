import Foundation

// MARK: - Deterministic Visual Word Timing (Preserves Honest Provider Timeline)

struct VisualWord: Identifiable, Equatable {
    let id: String
    let text: String
    let startTime: Double
    let endTime: Double
}

enum KineticWordTiming {
    /// Uses authentic provider word-level timestamps whenever present (Enhanced LRC or LRCLIB lyricsfile).
    /// For line-level LRC files where every word shares the line's timestamp, computes deterministic,
    /// syllable- & punctuation-weighted visual windows strictly for kinetic rendering.
    static func visualWords(for line: LyricLine) -> [VisualWord] {
        guard !line.words.isEmpty else { return [] }

        let hasDistinctWordTiming = line.words.count > 1 && line.words.contains {
            abs($0.startTime - line.startTime) > 0.02 || abs($0.endTime - line.endTime) > 0.02
        }

        if hasDistinctWordTiming {
            return line.words.enumerated().map { idx, w in
                VisualWord(
                    id: "\(line.id)-\(idx)",
                    text: w.text,
                    startTime: w.startTime,
                    endTime: max(w.startTime + 0.06, w.endTime)
                )
            }
        }

        let tokens = line.words.map(\.text)
        let lineSpan = max(0.30, line.endTime - line.startTime)

        // Natural musical phrasing: fast rap/verses fill ~94% of the line window continuously into the next line,
        // while short phrases before long instrumental tails finish singing naturally without slow-motion crawling.
        let estimatedSingTime = Double(tokens.count) * 0.48 + 0.35
        let effectiveSpan: Double
        if lineSpan <= estimatedSingTime {
            effectiveSpan = max(0.28, lineSpan * 0.94)
        } else {
            let tailAllowance = min(1.5, (lineSpan - estimatedSingTime) * 0.25)
            effectiveSpan = max(0.28, min(lineSpan * 0.94, estimatedSingTime + tailAllowance))
        }

        let weights: [Double] = tokens.map { syllableWeight(for: $0) }
        let totalWeight = max(1.0, weights.reduce(0, +))

        var cursor = line.startTime
        var result: [VisualWord] = []
        result.reserveCapacity(tokens.count)

        for (idx, pair) in zip(tokens, weights).enumerated() {
            let (token, w) = pair
            let isLast = idx == tokens.count - 1
            let dur = max(0.08, effectiveSpan * (w / totalWeight))
            let targetEnd = isLast
                ? min(line.endTime, max(cursor + 0.08, line.startTime + effectiveSpan))
                : min(line.endTime, cursor + dur)
            result.append(VisualWord(
                id: "\(line.id)-\(idx)",
                text: token,
                startTime: cursor,
                endTime: max(cursor + 0.06, targetEnd)
            ))
            cursor = targetEnd
        }
        return result
    }

    /// Language-agnostic musical syllable weight (English, Romanized Punjabi/Hindi, Gurmukhi, Devanagari, CJK).
    private static func syllableWeight(for token: String) -> Double {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 1.0 }

        var vowelGroups = 0
        var prevWasVowel = false
        let latinVowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]
        var nonLatinCount = 0

        for ch in trimmed.lowercased() {
            if let scalar = ch.unicodeScalars.first, scalar.value > 0x024F {
                if !CharacterSet.punctuationCharacters.contains(scalar) {
                    nonLatinCount += 1
                }
                prevWasVowel = false
            } else if latinVowels.contains(ch) {
                if !prevWasVowel { vowelGroups += 1 }
                prevWasVowel = true
            } else {
                prevWasVowel = false
            }
        }

        let coreWeight: Double
        if nonLatinCount > 0 {
            coreWeight = Double(max(1, nonLatinCount)) * 0.85 + 1.1
        } else {
            let syllables = max(1, vowelGroups)
            coreWeight = Double(syllables) * 1.45 + Double(trimmed.count) * 0.28 + 0.75
        }

        var pauseBonus = 0.0
        if trimmed.hasSuffix(",") || trimmed.hasSuffix(";") || trimmed.hasSuffix("—") { pauseBonus += 1.1 }
        if trimmed.hasSuffix(".") || trimmed.hasSuffix("!") || trimmed.hasSuffix("?") { pauseBonus += 1.7 }
        return coreWeight + pauseBonus
    }
}
