import AppKit
import Testing
@testable import Tunn

struct SymbolTests {
    @Test func everySymbolExists() {
        for picture in LyricSymbols.pictures {
            #expect(NSImage(systemSymbolName: picture.symbol, accessibilityDescription: nil) != nil, "\(picture.symbol)")
        }
    }

    @Test func noWordOrSymbolIsListedTwice() {
        let words = LyricSymbols.pictures.flatMap(\.words).map(LyricSymbols.normalized)
        let repeated = Dictionary(grouping: words, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        #expect(repeated.isEmpty, "\(repeated)")
        #expect(Set(LyricSymbols.pictures.map(\.symbol)).count == LyricSymbols.pictures.count)
    }

    @Test func everyListedWordIsFound() {
        for picture in LyricSymbols.pictures {
            #expect(!picture.words.isEmpty)
            for word in picture.words { #expect(LyricSymbols.symbol(for: word) == picture.symbol, "\(word)") }
        }
    }

    @Test(arguments: [
        ("love", "heart.fill"), ("heartbreak", "heart.slash.fill"), ("rain", "cloud.rain.fill"), ("queen", "crown.fill"),
        ("dil", "heart.fill"), ("ਦਿਲ", "heart.fill"), ("दिल", "heart.fill"), ("ਚੰਨ", "moon.fill"), ("चाँद", "moon.fill"),
        ("ਮੀਂਹ", "cloud.rain.fill"), ("ਸੁਪਨੇ", "cloud.moon.fill"), ("दुनिया", "globe.americas.fill"), ("आँखें", "eye.fill"),
        ("corazón", "heart.fill"), ("corazon", "heart.fill"), ("fuego", "flame.fill"), ("lluvia", "cloud.rain.fill"), ("sueños", "cloud.moon.fill")
    ])
    func findsWordsInEachLanguage(word: String, symbol: String) {
        #expect(LyricSymbols.symbol(for: word) == symbol)
    }

    @Test(arguments: [
        ("LOVE!", "heart.fill"), ("\u{201C}Fire,\u{201D}", "flame.fill"), ("(moon)", "moon.fill"), ("heart's", "heart.fill"),
        ("Heart\u{2019}s,", "heart.fill"), ("stars'", "star.fill"), ("dancin'", "figure.dance"), ("cryin\u{2019}", "drop.fill"),
        ("ਦਿਲ,", "heart.fill"), ("दिल।", "heart.fill"), ("\u{00A1}Fuego!", "flame.fill"), ("CORAZÓN", "heart.fill")
    ])
    func ignoresCaseAndPunctuation(word: String, symbol: String) {
        #expect(LyricSymbols.symbol(for: word) == symbol)
    }

    @Test func differentWaysToTypeTheSameLettersMatch() {
        for word in ["corazón", "आवाज़", "ਸ਼ਹਿਰ", "ਖ਼ੁਸ਼ੀ", "सड़क"] {
            let composed = LyricSymbols.symbol(for: word.precomposedStringWithCanonicalMapping)
            #expect(composed != nil, "\(word)")
            #expect(composed == LyricSymbols.symbol(for: word.decomposedStringWithCanonicalMapping))
        }
    }

    @Test func marksInIndianScriptsAreKept() {
        // Without its vowel sign ਦਿਲ would become ਦਲ, which is another word.
        #expect(LyricSymbols.symbol(for: "ਦਲ") == nil)
        #expect(LyricSymbols.normalized("दुनिया") == "दुनिया")
    }

    @Test(arguments: [
        "I", "the", "to", "and", "is", "you", "me", "know", "it", "it's", "a", "my", "baby", "girl", "don't", "oh", "yeah", "gun",
        "sol", "mar", "din", "gaya", "sin", "win", "again", "hai", "ਹੈ", "मैं", "ਤੂੰ", "que", "", " ", "'", "...", "\u{1F525}"
    ])
    func commonAndUnclearWordsGetNone(word: String) {
        #expect(LyricSymbols.symbol(for: word) == nil)
    }
}
