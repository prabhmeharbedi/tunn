import AppKit
import SwiftUI
import Testing
@testable import Tunn

// MARK: - Lyrics never overlap

/// Placing words in the width that was measured must never need another row, or it lands on the next line.
@Test func measuredRowsMatchPlacedRows() {
    var generator = SystemRandomNumberGenerator()
    for _ in 0..<20_000 {
        let widths = (0..<Int.random(in: 1...14, using: &generator)).map { _ in CGFloat.random(in: 8...420, using: &generator) }
        let spacing = CGFloat.random(in: 6...22, using: &generator)
        let measured = FlowWordLayout.rows(widths: widths, spacing: spacing, maxWidth: .random(in: 200...1600, using: &generator))
        let widest = measured.map(\.width).max() ?? 0
        let placed = FlowWordLayout.rows(widths: widths, spacing: spacing, maxWidth: widest)
        #expect(placed.count <= measured.count, "\(widths) spacing \(spacing)")
    }
}

@Test func rowsKeepEveryWordInOrder() {
    let rows = FlowWordLayout.rows(widths: [100, 100, 100, 500, 50], spacing: 10, maxWidth: 320)
    #expect(rows.map(\.range) == [0..<3, 3..<4, 4..<5])
    #expect(rows.map(\.width) == [320, 500, 50])
    #expect(FlowWordLayout.rows(widths: [], spacing: 10, maxWidth: 100).isEmpty)
}

// MARK: - The stage stays centered

private let screens = [CGSize(width: 1300, height: 720), CGSize(width: 1920, height: 1080), CGSize(width: 2560, height: 1080),
                       CGSize(width: 3440, height: 1256), CGSize(width: 5120, height: 1440), CGSize(width: 780, height: 560)]

@Test(arguments: screens, [false, true])
func coverAndLyricsAreCentered(size: CGSize, isVinyl: Bool) {
    for lyricWidth in [CGFloat(300), 900, 1400, 5000] {
        for coverScale in [CGFloat(0.65), 1, 1.45] {
            let metrics = StageMetrics(size: size, coverScale: coverScale, isVinyl: isVinyl, lyrics: .init(column: lyricWidth, typical: lyricWidth * 0.6))
            let edges = metrics.groupEdges(in: size.width)
            #expect(edges.left >= -1 && edges.right <= size.width + 1, "\(size) \(lyricWidth) \(coverScale) \(edges)")
            guard !metrics.isPortrait, metrics.nudge > 0, edges.right < size.width - 1 else { continue }
            // What is seen, from the cover to the end of a typical line, has the same room on both sides.
            let left = edges.left + (isVinyl ? 0 : (metrics.coverColumn - metrics.coverSize) / 2)
            let right = edges.left + metrics.coverColumn + metrics.spacing + LyricMetrics.glowInset + lyricWidth * 0.6
            #expect(abs(left - (size.width - right)) < 1)
            #expect(metrics.coverSize + 170 <= size.height + 1)
        }
    }
}

@Test @MainActor func lyricColumnFitsMostLines() {
    let phrases = ["Tere naal pyaar", "Dil mera", "Tu hi tu", "Tere bin"]
    let short = (0..<24).map { String(format: "[00:%02d.00]", $0 * 2) + phrases[$0 % 4] + "\n" }.joined()
    let long = short + "[00:50.00]A much longer line than all of the others in this song, which should wrap instead of widening the column"
    func width(_ raw: String) -> CGFloat {
        LyricMetrics.columnWidth(lines: LyricsService.parseLRC(raw, totalDuration: 60).lines, style: .classicKaraoke, fontSize: 40, design: .default)
    }
    #expect(width(short) == width(long))
    #expect(width(short) > 200 && width(short) < 700)
}

// MARK: - Keys

@Test func playbackKeys() {
    func command(_ code: UInt16, _ text: String = "", _ held: NSEvent.ModifierFlags = []) -> PlayerCommand? {
        PlayerCommand(keyCode: code, characters: text, modifiers: held)
    }
    #expect(command(49, " ") == .playPause)
    // Arrow keys always report the function and number pad flags.
    #expect(command(124, "", [.function, .numericPad]) == .next && command(123, "", [.function, .numericPad]) == .previous)
    #expect(command(124, "", .command) == .next && command(124, "", .shift) == .forward && command(123, "", .shift) == .back)
    #expect(command(126) == .louder && command(125) == .quieter)
    #expect(command(3, "f") == .fullScreen && command(3, "f", .command) == nil)
    #expect(command(49, " ", [.control, .option]) == nil && command(0, "a") == nil)
    #expect(Set(PlayerCommand.allCases.map(\.keys)).count == PlayerCommand.allCases.count)
    #expect(StageBackdropMode.pureBlack.following == .gallery && StageBackdropMode.gallery.following == .liquidSilk)
}

/// Words turn italic as they are sung. If that made them narrower, a line could lose a row halfway through.
@Test(arguments: LyricStyle.allCases.filter(\.reservesItalic)) @MainActor func singingAWordNeverResizesIt(style: LyricStyle) {
    for word in ["Nobody", "home", "windows", "ਨੱਚਦੇ", "f"] {
        let sizes = [false, true].map { italic in
            NSHostingView(rootView: LyricWordBox(text: word, style: style, size: 40, design: .serif) {
                Text(word).font(.system(size: 40, weight: style.wordWeight, design: .serif)).italic(italic).fixedSize()
            }).fittingSize
        }
        #expect(abs(sizes[0].width - sizes[1].width) < 0.01, "\(word): \(sizes)")
    }
}
