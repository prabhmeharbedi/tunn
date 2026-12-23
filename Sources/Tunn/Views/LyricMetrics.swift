import AppKit
import SwiftUI

/// Sizes shared by the sung line, the lines around it and the stage that centers them.
enum LyricMetrics {
    /// Room for the glow at the sides, so it fades out instead of ending at a hard edge.
    static let glowInset: CGFloat = 44
    static let messagesWidth: CGFloat = 620

    static func wordSpacing(_ fontSize: CGFloat) -> CGFloat { max(7, fontSize * 0.27) }
    static func lineSpacing(_ fontSize: CGFloat) -> CGFloat { max(10, fontSize * 0.24) }

    static func words(in line: LyricLine) -> [String] {
        line.words.isEmpty ? line.text.split(separator: " ").map(String.init) : line.words.map(\.text)
    }

    /// A width that fits most lines of the song on one row, so the text fills its column and the stage looks centered.
    /// The longest few lines wrap.
    static func columnWidth(lines: [LyricLine], style: LyricStyle, fontSize: CGFloat, design: Font.Design) -> CGFloat {
        widths(lines: lines, style: style, fontSize: fontSize, design: design).column
    }

    static func widths(lines: [LyricLine], style: LyricStyle, fontSize: CGFloat, design: Font.Design) -> LyricWidths {
        let size = style.sungFontSize(fontSize)
        let font = style.measuringFont(size: size, design: style.wordDesign(design))
        let spacing = wordSpacing(size)
        var widestWord: CGFloat = 0
        let widths = lines.map { line -> CGFloat in
            let words = words(in: line).map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            widestWord = max(widestWord, words.max() ?? 0)
            return words.reduce(0, +) + spacing * CGFloat(max(0, words.count - 1))
        }.sorted()
        guard !widths.isEmpty else { return LyricWidths(column: size * 10, typical: size * 10) }
        let common = widths[Int(Double(widths.count - 1) * 0.88)]
        // One word alone on a second row looks like a mistake, so a slightly longer line still sets the width.
        let longest = widths.last ?? common
        let column = ceil(max(longest <= common * 1.3 ? longest : common, widestWord, size * 6)) + 2
        return LyricWidths(column: column, typical: min(column, widths[widths.count / 2]))
    }
}

struct LyricWidths: Equatable {
    /// Fits most lines on one row.
    let column: CGFloat
    /// Half of the lines are shorter than this. The eye balances the stage on it, not on the few longest lines.
    let typical: CGFloat
}

/// Measuring a whole song is only repeated when the song or the text settings change.
@MainActor
final class LyricColumnCache {
    static let shared = LyricColumnCache()
    private struct Key: Equatable {
        let first: String?, last: String?, count: Int
        let style: LyricStyle, fontSize: CGFloat, design: Font.Design
    }
    private var saved: [(key: Key, widths: LyricWidths)] = []
    private let limit = 4

    func widths(lines: [LyricLine], style: LyricStyle, fontSize: CGFloat, design: Font.Design) -> LyricWidths {
        let key = Key(first: lines.first?.text, last: lines.last?.text, count: lines.count, style: style, fontSize: fontSize, design: design)
        if let hit = saved.first(where: { $0.key == key }) { return hit.widths }
        let widths = LyricMetrics.widths(lines: lines, style: style, fontSize: fontSize, design: design)
        saved = [(key, widths)] + saved.prefix(limit - 1)
        return widths
    }
}

extension LyricStyle {
    func sungFontSize(_ fontSize: CGFloat) -> CGFloat {
        switch self {
        case .posterEditorial: return fontSize * 1.24
        case .editorialSerif: return fontSize * 1.15
        case .messages: return max(16, fontSize * 0.64)
        default: return fontSize * 1.12
        }
    }

    var wordWeight: Font.Weight {
        switch self {
        case .neonGlow, .fisheye: return .heavy
        case .posterEditorial, .messages: return .semibold
        case .editorialSerif: return .regular
        case .cinematicSubtitles: return .medium
        default: return .bold
        }
    }

    func wordDesign(_ chosen: Font.Design) -> Font.Design {
        switch self {
        case .editorialSerif, .posterEditorial: return .serif
        case .neonGlow: return .rounded
        default: return chosen
        }
    }

    /// These styles roll the whole song past. The others show one line at a time in the middle.
    var fillsColumn: Bool {
        switch self {
        case .classicKaraoke, .ship3D, .fisheye, .neonGlow, .messages, .editorialSerif, .posterEditorial: return true
        case .depth, .drift, .constellation, .wheel, .wall, .orbit, .flight, .gravity, .rain, .concert, .sunset, .window, .mosaic, .echo, .glassPill, .typewriter, .cinematicSubtitles: return false
        }
    }

    var reservesItalic: Bool { self == .editorialSerif || self == .posterEditorial }

    fileprivate func measuringFont(size: CGFloat, design: Font.Design) -> NSFont {
        let weight: NSFont.Weight
        switch wordWeight {
        case .heavy: weight = .heavy
        case .semibold: weight = .semibold
        case .medium: weight = .medium
        case .regular: weight = .regular
        default: weight = .bold
        }
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let system: NSFontDescriptor.SystemDesign
        switch design {
        case .serif: system = .serif
        case .rounded: system = .rounded
        case .monospaced: system = .monospaced
        default: system = .default
        }
        return base.fontDescriptor.withDesign(system).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }
}
