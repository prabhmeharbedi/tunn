import AppKit

/// The cover fills the screen and the words pass behind the person on it.
@MainActor
final class DepthScene: LyricScene {
    /// A few words that are on the screen together, set like a poster.
    private struct Card { let words: [SceneWord]; let leave: Double; let leaving: Double; var opens = -Double.infinity }
    private struct Placed { let word: SceneWord; let ink: DepthInk; let glow: CALayer; let home: CGPoint; let cap: CGFloat }
    private final class Poster {
        let layer = CALayer()
        let plan: DepthLayout.Plan
        var placed: [Placed] = []
        var made = 0
        /// The one word that takes the color of the song, because it stands for a thing, such as heart or moon.
        let key: Int?
        init(plan: DepthLayout.Plan, key: Int?) { self.plan = plan; self.key = key }
    }

    let root = CALayer()
    private let back = CALayer(), surround = CALayer(), plate = CALayer(), dim = CALayer(), light = CAGradientLayer()
    private let behind = CALayer(), front = CALayer()
    private let person = CALayer(), shadow = CALayer(), subject = CALayer(), rim = CALayer()
    private let shade = CAGradientLayer(), blobs = [CAGradientLayer(), CAGradientLayer(), CAGradientLayer()]

    private var stage: SceneStage?
    private var art: SceneCoverArt?
    private var cards: [Card] = []
    private var posters: [Int: Poster] = [:]
    private var plans: DepthPlans?
    private var coverFrame = CGRect.zero
    private static let slowest = 0.24

    init() {
        root.masksToBounds = true
        root.backgroundColor = .black
        for layer in [surround, plate] { back.addSublayer(layer) }
        for layer in blobs { layer.type = .radial; layer.startPoint = CGPoint(x: 0.5, y: 0.5); layer.endPoint = CGPoint(x: 1, y: 1); back.addSublayer(layer) }
        for layer in [subject, rim] { person.addSublayer(layer) }
        for layer in [back, shade, dim, light, behind, shadow, person, front] { root.addSublayer(layer) }
        dim.backgroundColor = .black
        light.type = .radial
        light.startPoint = CGPoint(x: 0.5, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 1)
        shade.colors = [0.42, 0, 0, 0.5].map { NSColor.black.withAlphaComponent($0).cgColor }
        shade.locations = [0, 0.24, 0.7, 1]
        // A gentle lens, so words can come from further back.
        var lens = CATransform3DIdentity
        lens.m34 = -1 / 1600
        behind.sublayerTransform = lens
        front.sublayerTransform = lens
    }

    func prepare(_ stage: SceneStage) {
        self.stage = stage
        cards = Self.cards(stage)
        art = stage.cover.flatMap(SceneCoverArt.ready)
        arrange(stage)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, stage.size.width > 1, stage.size.height > 1 else { return }
        if art == nil, let cover = stage.cover, let ready = SceneCoverArt.ready(for: cover) {
            art = ready
            arrange(stage)
        }
        let time = moment.time, current = cards.lastIndex { ($0.words.first?.start ?? 0) - 0.08 <= time }
        let near = [(current ?? 0) - 1, current ?? 0, (current ?? -1) + 1].filter(cards.indices.contains)
        for index in posters.keys where !near.contains(index) { posters.removeValue(forKey: index)?.layer.removeFromSuperlayer() }
        var presence = 0.0
        for index in near {
            let isNeeded = index <= (current ?? -1), isGone = isNeeded && time >= cards[index].leave + cards[index].leaving
            guard !isGone else { posters[index]?.layer.isHidden = true; continue }
            let poster = posters[index] ?? open(cards[index], index: index, stage)
            // The next words are drawn one per frame before they are needed.
            fill(poster, cards[index], stage, limit: isNeeded ? .max : 1)
            poster.layer.isHidden = !isNeeded
            if isNeeded { presence = max(presence, pose(poster, cards[index], stage, moment)) }
        }
        move(moment, stage, presence: presence)
    }

    // MARK: Picture

    /// Three planes that slide against each other as if a camera moved past them.
    private func move(_ moment: SceneMoment, _ stage: SceneStage, presence: Double) {
        let sway = stage.reducesMotion ? 0 : 1.0, time = moment.time, size = stage.size
        let camera = CGPoint(x: sin(time * 0.31) * 0.7 + sin(time * 0.83 + 1) * 0.3, y: cos(time * 0.27) * 0.7 + sin(time * 0.61) * 0.3)
        let reach = min(size.width, size.height) * 0.022 * CGFloat(sway)
        let drift = sin(time * 0.19) * sway
        func shift(_ depth: CGFloat, _ scale: Double) -> CATransform3D {
            CATransform3DScale(CATransform3DMakeTranslation(camera.x * reach * depth, camera.y * reach * depth * 0.45, 0), CGFloat(scale), CGFloat(scale), 1)
        }
        back.transform = shift(-0.75, 1.03 - 0.008 * drift)
        behind.transform = shift(0.1, 1)
        // The subject grows from its feet, so its cut edge never lifts off the bottom of the screen.
        let breath = 1.014 + 0.010 * drift + (moment.beat * 0.009 + moment.bass * 0.004) * sway
        person.transform = shift(1, breath)
        shadow.transform = CATransform3DTranslate(shift(1.5, breath * 1.012), -reach * 0.6, reach * 0.9, 0)
        shadow.opacity = Float(0.12 + 0.63 * presence)
        dim.opacity = Float((art == nil && stage.cover != nil ? 0.3 : 0) + (stage.cover == nil ? 0 : (art?.subject == nil ? 0.28 : 0.36)) * presence)
        light.opacity = Float((0.13 + 0.12 * moment.bass * sway) * (0.35 + 0.65 * presence))
        rim.opacity = Float((0.10 + 0.32 * moment.beat * sway) * (0.4 + 0.6 * presence))
        guard stage.cover == nil else { return }
        for (index, blob) in blobs.enumerated() {
            let turn = time * (0.10 + 0.03 * Double(index)) * sway + Double(index) * 2.2
            blob.position = CGPoint(x: size.width * CGFloat(0.5 + 0.38 * cos(turn)), y: size.height * CGFloat(0.55 + 0.36 * sin(turn * 1.3)))
        }
    }

    private func arrange(_ stage: SceneStage) {
        posters.values.forEach { $0.layer.removeFromSuperlayer() }
        posters = [:]
        let size = stage.size, whole = CGRect(origin: .zero, size: size)
        let place = SubjectShape.place(art?.shape, on: size)
        // Until the wide picture is ready the plain cover has to reach every edge.
        let fill = max(size.width, size.height) * 1.06
        coverFrame = art == nil ? CGRect(x: (size.width - fill) / 2, y: (size.height - fill) / 2, width: fill, height: fill) : place.frame
        plans = DepthPlans(DepthLayout(stage: stage, shape: art?.shape, cover: coverFrame), cards: cards.map { $0.words.map(\.text) }, seed: stage.songID)
        for layer in [back, dim, behind, front, shade] { layer.frame = whole }
        let hasCover = stage.cover != nil
        plate.contents = art?.plate ?? stage.cover?.full
        plate.frame = coverFrame
        surround.contents = art?.surround
        let around = SceneCoverArt.surroundFrame
        surround.frame = CGRect(x: coverFrame.minX + around.minX * coverFrame.width, y: coverFrame.minY + around.minY * coverFrame.height,
                                width: around.width * coverFrame.width, height: around.height * coverFrame.height)
        for layer in [person, shadow] {
            layer.anchorPoint = CGPoint(x: art?.shape?.bounds.midX ?? 0.5, y: 1)
            layer.bounds = CGRect(origin: .zero, size: coverFrame.size)
            layer.position = CGPoint(x: coverFrame.minX + layer.anchorPoint.x * coverFrame.width, y: coverFrame.maxY)
        }
        // A thumbnail shows these at a small part of their size. Without smaller copies they would sparkle.
        for layer in [plate, surround, subject, rim] { layer.minificationFilter = coverFrame.width * stage.scale < 900 ? .trilinear : .linear }
        shadow.contents = art?.shadow
        subject.contents = art?.subject
        rim.contents = art?.rim
        for layer in [subject, rim] { layer.frame = person.bounds }
        person.mask = place.fades.isEmpty ? nil : Self.fade(place.fades, person.bounds)

        // Two colors only. A third one between them turns to mud.
        let mid = Self.lifted(stage.palette.primary)
        light.colors = [mid.withAlphaComponent(0.8).cgColor, mid.withAlphaComponent(0.25).cgColor, mid.withAlphaComponent(0).cgColor]
        light.bounds = CGRect(x: 0, y: 0, width: size.width * 1.3, height: size.height * 1.3)
        let center = art?.shape?.bounds.midX ?? 0.5
        light.position = CGPoint(x: coverFrame.minX + center * coverFrame.width, y: size.height * 0.45)
        for (blob, color) in zip(blobs, [mid, Self.lifted(stage.palette.secondary), mid]) {
            blob.isHidden = hasCover
            let wide = max(size.width, size.height) * 1.15
            blob.bounds = CGRect(x: 0, y: 0, width: wide, height: wide)
            blob.colors = [0.42, 0.14, 0].map { color.withAlphaComponent($0).cgColor }
        }
    }

    /// Lets the subject dissolve where the cover ends in the middle of the screen.
    private static func fade(_ edges: Set<CGRectEdge>, _ bounds: CGRect) -> CALayer {
        let mask = CAGradientLayer(), clear = NSColor.clear.cgColor, solid = NSColor.black.cgColor
        mask.frame = bounds
        let isVertical = edges.contains(.minYEdge)
        mask.startPoint = isVertical ? CGPoint(x: 0.5, y: 0) : CGPoint(x: 0, y: 0.5)
        mask.endPoint = isVertical ? CGPoint(x: 0.5, y: 1) : CGPoint(x: 1, y: 0.5)
        mask.colors = [isVertical || edges.contains(.minXEdge) ? clear : solid, solid, solid, edges.contains(.maxXEdge) ? clear : solid]
        mask.locations = [0, 0.2, 0.8, 1]
        return mask
    }

    private static func lifted(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .systemPurple
        return NSColor(hue: rgb.hueComponent, saturation: min(0.75, rgb.saturationComponent), brightness: max(0.85, rgb.brightnessComponent), alpha: 1)
    }

    // MARK: Words

    private func open(_ card: Card, index: Int, _ stage: SceneStage) -> Poster {
        let plan = plans?.plan(index) ?? .init(spots: [], isInFront: true)
        let poster = Poster(plan: plan, key: card.words.count < 2 ? nil : card.words.indices.last { card.words[$0].symbol != nil })
        poster.layer.frame = CGRect(origin: .zero, size: stage.size)
        (plan.isInFront ? front : behind).addSublayer(poster.layer)
        posters[index] = poster
        return poster
    }

    private func fill(_ poster: Poster, _ card: Card, _ stage: SceneStage, limit: Int) {
        for _ in 0..<min(limit, poster.plan.spots.count - poster.made) {
            let spot = poster.plan.spots[poster.made]
            defer { poster.made += 1 }
            guard card.words.indices.contains(spot.word) else { continue }
            let isKey = poster.key == spot.word
            guard let ink = DepthInk(spot, color: isKey ? Self.lifted(stage.palette.accent) : stage.palette.ink, scale: stage.scale) else { continue }
            let glow = CALayer()
            // The glow has no detail, so a small picture is enough.
            if let picture = SceneText.picture(spot.text, font: spot.font, color: Self.lifted(isKey ? stage.palette.accent : stage.palette.primary),
                                               softness: spot.font.pointSize * 0.17, scale: DepthInk.softScale(spot.font) * 0.6) {
                glow.contents = picture.soft
                glow.bounds = CGRect(x: 0, y: 0, width: picture.size.width + picture.padding * 2, height: picture.size.height + picture.padding * 2)
            }
            poster.layer.addSublayer(glow)
            poster.layer.addSublayer(ink.ghost)
            poster.layer.addSublayer(ink.layer)
            poster.placed.append(Placed(word: card.words[spot.word], ink: ink, glow: glow, home: spot.center, cap: spot.cap))
        }
    }

    /// - Returns: how much of the card can be seen, 0 to 1.
    private func pose(_ poster: Poster, _ card: Card, _ stage: SceneStage, _ moment: SceneMoment) -> Double {
        let time = moment.time, sway = stage.reducesMotion ? 0 : 1.0
        let gone = Ease.inOut(Ease.span(time, from: card.leave, lasting: card.leaving))
        let start = card.words.first?.start ?? 0
        // A slow push towards the viewer while the card fills up, then it falls back behind the subject.
        let push = 0.985 + 0.035 * Ease.span(time, from: start, lasting: max(1.5, card.leave - start)) * sway
        let source = poster.plan.isInFront ? nil : art?.shape.map { coverFrame.minX + $0.bounds.midX * coverFrame.width }
        // Words end where they came from: they are pulled in behind the subject.
        let pull = 1 - (source == nil ? 0.10 : 0.42) * gone * gone * sway
        let toward = (source ?? stage.size.width / 2) - stage.size.width / 2
        poster.layer.transform = CATransform3DScale(CATransform3DMakeTranslation(toward * CGFloat(1 - pull), 0, 0), CGFloat(push * pull), CGFloat(push * pull), 1)
        poster.layer.opacity = Float(1 - gone * gone)
        let arrival = Ease.inOut(Ease.span(time, from: max(start - 0.05, card.opens), lasting: 0.35))
        for item in poster.placed {
            let length = min(0.62, max(0.3, item.word.end - item.word.start))
            // A word that had to wait hurries, so it is still finished on time.
            let begin = max(item.word.start - 0.07, card.opens)
            let entrance = Ease.span(time, from: begin, lasting: max(0.1, item.word.start - 0.07 + length - begin))
            item.ink.reveal(min(1, entrance * 1.15), ghost: 0.11 * arrival)
            let landed = Ease.out(entrance)
            // Words lean out from behind the subject and settle on their faint outline. Without a subject they rise.
            let side: CGFloat = source.map { $0 < item.home.x ? -1 : 1 } ?? 0
            let slide = CGFloat((1 - landed) * 0.12 * sway) * item.cap * side
            let rise = CGFloat((1 - landed) * (source == nil ? 0.2 : 0.06) * sway) * item.cap
            let point = CGPoint(x: item.home.x + slide, y: item.home.y + rise)
            let sung = Ease.inOut(Ease.span(time, from: item.word.end, lasting: 0.5))
            let size = 1 + CGFloat((1 - landed) * 0.06 * sway)
            item.ink.ghost.position = item.home
            for layer in [item.ink.layer, item.glow] {
                layer.position = point
                layer.transform = CATransform3DMakeScale(size, size, 1)
            }
            item.ink.layer.opacity = Float(1 - 0.2 * sung)
            item.glow.opacity = Float(Ease.inOut(entrance) * (0.6 - 0.4 * sung) * (0.8 + 0.2 * moment.bass * sway))
        }
        return Ease.inOut(Ease.span(time, from: start - 0.1, lasting: 0.4)) * (1 - gone)
    }

    // MARK: Cards

    private static func cards(_ stage: SceneStage) -> [Card] {
        // A dash or a note sign alone would become a huge, meaningless mark.
        var groups = stage.lines.flatMap { split($0.words.filter { $0.text.contains { $0.isLetter || $0.isNumber } }) }
        // The title stands in for words while there are none.
        let first = groups.first?.first?.start ?? .infinity
        if first > 3 {
            let names = stage.title.split(separator: " ").prefix(6).map(String.init)
            let title = names.enumerated().map { SceneWord(text: $1, start: 0.3 + Double($0) * 0.22, end: 0.6 + Double($0) * 0.22, symbol: nil) }
            if !title.isEmpty { groups.insert(title, at: 0) }
        }
        let cards = groups.enumerated().map { index, words in
            let next = index + 1 < groups.count ? groups[index + 1].first?.start ?? .infinity : .infinity
            let last = words.last, isTitle = index == 0 && first > 3
            let rest = isTitle ? Double.infinity : max(last?.end ?? 0, (last?.start ?? 0) + 0.5) + 1.8
            // Almost gone when the next word appears, but the last word is always seen.
            let leave = min(rest, max(next - 0.19, (last?.start ?? 0) + 0.1))
            // Very fast words have to clear the way faster, or two cards would lie on top of each other.
            return Card(words: words, leave: leave, leaving: (next + 0.05 - leave).clamped(to: 0.07...slowest))
        }
        return cards.enumerated().map { index, card in
            guard index > 0 else { return card }
            // The new words wait until the old ones are mostly gone. That only takes effect when words are very fast.
            return Card(words: card.words, leave: card.leave, leaving: card.leaving, opens: cards[index - 1].leave + cards[index - 1].leaving * 0.6)
        }
    }

    /// Groups of a few words. Fast words stay together longer, so nothing flickers.
    private static func split(_ words: [SceneWord]) -> [[SceneWord]] {
        var groups: [[SceneWord]] = [[]]
        for (index, word) in words.enumerated() {
            let group = groups[groups.count - 1], letters = group.map(\.text.count).reduce(0, +)
            let isFull = group.count >= 3 || letters + word.text.count > 15 || (group.last?.text.last.map { ",.;!?".contains($0) } ?? false)
            let lasted = word.start - (group.first?.start ?? word.start)
            let isLonely = index == words.count - 1 && word.text.count < 5 && group.count < 5
            if !group.isEmpty, isFull, lasted > 0.9 || group.count >= 6, !isLonely { groups.append([]) }
            groups[groups.count - 1].append(word)
        }
        return groups.filter { !$0.isEmpty }
    }
}

/// A huge word that appears out of a blur from its first letter to its last. Its blur is a small picture, because blurring
/// something as wide as the screen in full detail takes longer than a frame.
@MainActor
private final class DepthInk {
    let layer = CALayer()
    /// The word very faint, so the whole poster can be seen while it fills with light.
    let ghost = CALayer()
    private let sharp = CALayer(), soft = CALayer(), sharpMask = CAGradientLayer(), softMask = CAGradientLayer()
    private let isRightToLeft: Bool

    /// Pixels per point for a blurred word. Blur hides that these are few.
    static func softScale(_ font: NSFont) -> CGFloat { min(1, 60 / max(1, font.pointSize)) }

    /// Letters taller than this many pixels are drawn a little smaller. Nobody can tell, and drawing them stays within a frame on a 5K screen.
    static func sharpScale(_ font: NSFont, _ scale: CGFloat) -> CGFloat { min(scale, max(1, 700 / max(1, font.pointSize))) }

    init?(_ spot: DepthLayout.Spot, color: NSColor, scale: CGFloat) {
        guard let clear = SceneText.picture(spot.text, font: spot.font, color: color, softness: 0, scale: Self.sharpScale(spot.font, scale)),
              let blurred = SceneText.picture(spot.text, font: spot.font, color: color, softness: spot.font.pointSize * 0.07, scale: Self.softScale(spot.font)) else { return nil }
        isRightToLeft = clear.isRightToLeft
        layer.bounds = CGRect(origin: .zero, size: clear.size)
        for (part, image, mask, padding) in [(soft, blurred.soft, softMask, blurred.padding), (sharp, clear.sharp, sharpMask, clear.padding)] {
            part.frame = layer.bounds.insetBy(dx: -padding, dy: -padding)
            part.contents = image
            mask.frame = part.bounds
            mask.startPoint = CGPoint(x: 0, y: 0.5)
            mask.endPoint = CGPoint(x: 1, y: 0.5)
            layer.addSublayer(part)
        }
        ghost.bounds = sharp.bounds
        ghost.contents = clear.sharp
    }

    /// - Parameter amount: 0 is not there yet, 1 is sharp from end to end.
    func reveal(_ amount: Double, ghost faint: Double) {
        let isDone = amount >= 1
        layer.isHidden = amount <= 0
        ghost.isHidden = isDone
        ghost.opacity = Float(faint)
        soft.isHidden = isDone
        sharp.mask = isDone ? nil : sharpMask
        soft.mask = isDone ? nil : softMask
        guard amount > 0, !isDone else { return }
        // Both edges run past the end, so the last letter is fully sharp when the move is over.
        let edge = 0.34, front = amount * (1 + edge * 2)
        wipe(sharpMask, solidUntil: front - edge * 2, clearFrom: front - edge)
        wipe(softMask, solidUntil: front - edge, clearFrom: front)
        soft.opacity = Float(1 - Ease.inOut((amount - 0.7) / 0.3))
    }

    private func wipe(_ mask: CAGradientLayer, solidUntil: Double, clearFrom: Double) {
        let solid = NSColor.black.cgColor, clear = NSColor.clear.cgColor
        mask.colors = isRightToLeft ? [clear, solid] : [solid, clear]
        mask.locations = isRightToLeft ? [NSNumber(value: 1 - clearFrom), NSNumber(value: 1 - solidUntil)] : [NSNumber(value: solidUntil), NSNumber(value: clearFrom)]
    }
}

/// Plans for all words of a song, made ahead in the background, because a search takes about as long as a frame.
final class DepthPlans: @unchecked Sendable {
    private let layout: DepthLayout, cards: [[String]], seed: String
    private let lock = NSLock()
    private var made: [Int: DepthLayout.Plan] = [:]

    init(_ layout: DepthLayout, cards: [[String]], seed: String) {
        self.layout = layout
        self.cards = cards
        self.seed = seed
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // Stops when the scene has moved on to another size or song.
            for index in cards.indices { guard self?.plan(index) != nil else { return } }
        }
    }

    /// The same plan whether it was made ahead or is made now.
    func plan(_ index: Int) -> DepthLayout.Plan {
        if let plan = lock.withLock({ made[index] }) { return plan }
        let plan = layout.plan(cards[index], seed: "\(index)\(seed)")
        lock.withLock { made[index] = plan }
        return plan
    }
}
