import AppKit
import simd

/// Light around the edge of the screen that goes around the camera housing: a hot white tube at the bezel that melts
/// into color and a wide soft glow. Runs on the same host as the lyric scenes.
///
/// For this scene only, `stage.insets` is the camera housing: `left` is its width and `top` its height, and it hangs from
/// the middle of the top edge. Without a housing both are 0. `stage.textScale` is the thickness of the light, 1 is normal.
///
/// How it works: the light is worked out along the outline, then painted into one very small picture. Layers along the
/// edges each show a part of that picture, stretched where the light changes slowly and pixel for pixel where the tube
/// is sharp. So no layer needs a mask or a blur, and nothing at all covers the middle of the screen.
@MainActor
final class RimScene: LyricScene {
    let root = CALayer()
    private var picture: RimPicture?
    private var flow: RimFlow?
    private var tiles: [CALayer] = []
    private var stage: SceneStage?

    func prepare(_ stage: SceneStage) {
        // A new song only changes the colors, so the picture can keep its shape.
        let old = self.stage
        self.stage = stage
        if old?.size != stage.size || old?.scale != stage.scale || old?.textScale != stage.textScale
            || !NSEdgeInsetsEqual(old?.insets ?? NSEdgeInsets(), stage.insets) { build(stage) }
        flow = RimFlow(stage, ripple: picture?.ripple ?? 1)
    }

    private func build(_ stage: SceneStage) {
        tiles.forEach { $0.removeFromSuperlayer() }
        tiles = []
        picture = RimPicture(stage)
        guard let picture else { return }
        tiles = picture.tiles.map { tile in
            let layer = CALayer()
            layer.frame = tile.frame
            layer.contentsRect = picture.contentsRect(of: tile)
            layer.contentsScale = stage.scale
            root.addSublayer(layer)
            return layer
        }
    }

    func draw(_ moment: SceneMoment) {
        guard let picture, let flow, moment.time.isFinite else { return }
        let image = picture.paint(flow.light(at: moment))
        for tile in tiles { tile.contents = image }
    }
}

// MARK: - Light along the outline

/// The brightness and color of the light at every place along the outline.
private struct RimFlow {
    struct Light { var tube, near, far: SIMD4<Float> }
    /// Places along the outline. A power of two, so going around is cheap.
    static let places = 256

    /// One long bright region: a short head and a long tail that melts from one color into the other.
    /// Lengths are parts of the whole outline.
    private struct Stream { let start, lap, sway, swayLap, ahead, behind, power: Double; let head, tail: Float }
    private static let streams = [
        // One leads, one comes the other way, a small quick one passes through both. The rest stays dark, so the eye can follow.
        Stream(start: 0.02, lap: 14, sway: 0.022, swayLap: 7.3, ahead: 0.085, behind: 0.46, power: 1.05, head: 1, tail: 0),
        Stream(start: 0.62, lap: -21, sway: 0.030, swayLap: 9.1, ahead: 0.075, behind: 0.32, power: 0.78, head: 0, tail: 0.7),
        Stream(start: 0.40, lap: 9, sway: 0.016, swayLap: 5.7, ahead: 0.055, behind: 0.15, power: 0.34, head: 0.5, tail: 0.2),
    ]

    private let first, second: SIMD4<Float>
    private let isCalm: Bool
    /// How much the waves in the light show, 0 to 1.
    private let ripple: Float

    init(_ stage: SceneStage, ripple: Float) {
        self.ripple = ripple
        (first, second) = (Self.glowing(stage.palette.primary), Self.glowing(stage.palette.secondary))
        isCalm = stage.reducesMotion
    }

    /// Dark and dull cover colors become the color of a lamp. Greys stay white light.
    private static func glowing(_ color: NSColor) -> SIMD4<Float> {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        let raw = SIMD4<Float>(Float(rgb.redComponent), Float(rgb.greenComponent), Float(rgb.blueComponent), 0)
        let top = raw.max(), low = min(raw.x, raw.y, raw.z)
        guard top > 0.02 else { return SIMD4(0.8, 0.86, 1, 0) }
        let full = raw / top
        guard low / top < 0.88 else { return full }
        // Dull colors get more contrast between the channels until they glow. Rich ones stay the color they are.
        let lift = (log(0.22) / log(max(0.01, low / top))).clamped(to: 1...2.4)
        return SIMD4(pow(full.x, lift), pow(full.y, lift), pow(full.z, lift), 0)
    }

    func light(at moment: SceneMoment) -> [Light] {
        let time = moment.time * (isCalm ? 0.3 : 1), beat = isCalm ? 0 : moment.beat.clamped(to: 0...1)
        let bass = Float(moment.bass.clamped(to: 0...1)) * (isCalm ? 0.3 : 1), energy = Float(moment.energy.clamped(to: 0...1))
        let count = Self.places
        var color = [SIMD4<Float>](repeating: .zero, count: count), flash = color
        for (index, stream) in Self.streams.enumerated() {
            let turn = time / stream.lap + stream.start + stream.sway * sin(time * 2 * .pi / stream.swayLap + Double(index) * 2)
            let tail = stream.behind * (1 + 0.14 * sin(time * 0.55 + Double(index) * 2.4)), head = mixed(stream.head)
            let isForward = stream.lap > 0
            add(head, fadingTo: mixed(stream.tail), power: Float(stream.power), at: turn, before: isForward ? tail : stream.ahead,
                after: isForward ? stream.ahead : tail, to: &color)
            if beat > 0.01 { addFlare(head, power: beat * (0.45 + 0.4 * stream.power), beat: beat, at: turn, to: &flash) }
        }
        let thread = 0.045 + 0.04 * energy, swell = 1 + 0.9 * bass
        // Every wave below comes around to the same height after this long.
        let clock = Float(time.truncatingRemainder(dividingBy: 20 * .pi))
        return (0..<count).map { place in
            let angle = Float(place) / Float(count) * 2 * .pi
            // The depth of the light rises and falls in slow waves.
            let wave = 1 + ripple * (0.17 * sin(angle * 3 - clock * 0.8) + 0.12 * sin(angle * 5 + clock * 1.3))
            let steady = color[place] + mixed(0.5 + 0.5 * sin(angle + clock * 0.2)) * thread
            let all = steady + flash[place], bright = min(1.6, all.max())
            let white = SIMD4<Float>(1, 1, 1, 0) * (bright * bright)
            return Light(tube: all * (4.4 + bass) + white * 3.6,
                         near: (steady * (wave * swell) + flash[place] * 1.3) * 1.15,
                         far: (steady * ((0.25 + bright) * wave * wave * swell) + flash[place]) * 0.6)
        }
    }

    private func mixed(_ part: Float) -> SIMD4<Float> { first + (second - first) * part }

    /// A beat lights the head of a stream, and the light runs out from there to both sides while it fades.
    private func addFlare(_ color: SIMD4<Float>, power: Double, beat: Double, at turn: Double, to light: inout [SIMD4<Float>]) {
        let run = (1 - beat) * 0.07, size = 0.075 + run * 0.6
        for side in [-1.0, 1.0] {
            add(color, fadingTo: color, power: Float(power * 0.5), at: turn + side * run, before: size, after: size, to: &light)
        }
    }

    private func add(_ color: SIMD4<Float>, fadingTo end: SIMD4<Float>, power: Float, at turn: Double, before: Double, after: Double, to light: inout [SIMD4<Float>]) {
        let count = Double(Self.places), middle = (turn - floor(turn)) * count
        let from = Int((middle - before * count).rounded(.up)), to = Int(floor(middle + after * count))
        guard from <= to else { return }
        let fall = (Float(1 / (before * count)), Float(1 / (after * count))), change = end - color
        for place in from...to {
            let away = Float(Double(place) - middle), reach = min(1, abs(away) * (away < 0 ? fall.0 : fall.1)), rest = 1 - reach
            // Flat at both ends, so the light has no point at its middle and no visible end.
            light[place & (Self.places - 1)] += (color + change * reach) * (power * rest * rest * (1 + 2 * reach))
        }
    }
}

// MARK: - The outline

/// The edge of the screen, clockwise from the top left, with the housing cut out.
private struct RimOutline {
    struct Piece {
        let from, to: SIMD2<Float>
        /// Middle of the circle for a corner, nil for a straight piece.
        let center: SIMD2<Float>?
        /// The light side of a corner is inside its circle, except under the housing.
        let isLitInside: Bool
        let start, length: Float
    }
    private(set) var pieces: [Piece] = []
    private(set) var length: Float = 0

    init(size: CGSize, top: CGFloat, bottom: CGFloat, housing: CGRect?) {
        let w = size.width, h = size.height
        var at = CGPoint(x: top, y: 0)
        func line(_ x: CGFloat, _ y: CGFloat) { add(from: at, to: CGPoint(x: x, y: y)); at = CGPoint(x: x, y: y) }
        func bend(_ x: CGFloat, _ y: CGFloat, around center: CGPoint, litInside: Bool = true) {
            add(from: at, to: CGPoint(x: x, y: y), center: center, isLitInside: litInside)
            at = CGPoint(x: x, y: y)
        }
        if let housing {
            let small = min(6, housing.height * 0.2), round = min(10, housing.height * 0.36), l = housing.minX, r = housing.maxX, b = housing.maxY
            line(l - small, 0)
            bend(l, small, around: CGPoint(x: l - small, y: small))
            line(l, b - round)
            bend(l + round, b, around: CGPoint(x: l + round, y: b - round), litInside: false)
            line(r - round, b)
            bend(r, b - round, around: CGPoint(x: r - round, y: b - round), litInside: false)
            line(r, small)
            bend(r + small, 0, around: CGPoint(x: r + small, y: small))
        }
        line(w - top, 0)
        bend(w, top, around: CGPoint(x: w - top, y: top))
        line(w, h - bottom)
        bend(w - bottom, h, around: CGPoint(x: w - bottom, y: h - bottom))
        line(bottom, h)
        bend(0, h - bottom, around: CGPoint(x: bottom, y: h - bottom))
        line(0, top)
        bend(top, 0, around: CGPoint(x: top, y: top))
    }

    private mutating func add(from: CGPoint, to: CGPoint, center: CGPoint? = nil, isLitInside: Bool = true) {
        let a = SIMD2(Float(from.x), Float(from.y)), b = SIMD2(Float(to.x), Float(to.y))
        let chord = simd_distance(a, b)
        guard chord > 0.001 else { return }
        let run = center == nil ? chord : chord * .pi / (2 * Float(2).squareRoot())
        pieces.append(Piece(from: a, to: b, center: center.map { SIMD2(Float($0.x), Float($0.y)) }, isLitInside: isLitInside, start: length, length: run))
        length += run
    }

    /// How far a point is from the outline. Below 0 is outside the screen or inside the housing.
    func depth(_ point: SIMD2<Float>) -> Float {
        var best = Float.infinity
        for piece in pieces {
            var depth: Float
            if let center = piece.center {
                let away = point - center
                guard simd_dot(away, piece.from - center) >= 0, simd_dot(away, piece.to - center) >= 0 else { continue }
                depth = simd_distance(piece.from, center) - simd_length(away)
                if !piece.isLitInside { depth = -depth }
            } else {
                let way = simd_normalize(piece.to - piece.from), away = point - piece.from, along = simd_dot(away, way)
                guard along >= -0.01, along <= piece.length + 0.01 else { continue }
                depth = way.x * away.y - way.y * away.x
            }
            if abs(depth) < abs(best) { best = depth }
        }
        return best
    }

    /// How much light of each softness reaches a point, and from which place along the outline (0 to 1) most of it comes.
    /// Adding up every piece rounds the glow in the corners the way real light does.
    func glow(_ point: SIMD2<Float>, softness: SIMD3<Float>) -> (light: SIMD3<Float>, place: Float) {
        var light = SIMD3<Float>.zero, sum: Float = 0, offset: Float = 0, nearest = Float.infinity, home: Float = 0
        let reach = softness.max() * 3.4
        var found: [(place: Float, weight: Float)] = []
        for piece in pieces {
            let chord = simd_distance(piece.from, piece.to), way = (piece.to - piece.from) / chord
            let away = point - piece.from, along = simd_dot(away, way), aside = way.x * away.y - way.y * away.x
            guard abs(aside) < reach, along > -reach, along < chord + reach else { continue }
            var part = SIMD3<Float>.zero
            for i in 0..<3 {
                let s = softness[i] * Float(2).squareRoot()
                part[i] = exp(-aside * aside / (s * s)) * 0.5 * (erf((chord - along) / s) + erf(along / s))
            }
            light += part * (piece.length / chord)
            let near = min(max(along, 0), chord), gap = simd_length(SIMD2(along - near, aside)), place = piece.start + near / chord * piece.length
            if gap < nearest { (nearest, home) = (gap, place) }
            found.append((place, part.x + part.y * 0.3 + part.z * 0.1 + 1e-9))
        }
        for one in found {
            offset += remainder(one.place - home, length) * one.weight
            sum += one.weight
        }
        let place = sum > 0 ? (home + offset / sum) / length : 0
        return (light, place - floor(place))
    }
}

// MARK: - The small picture

@MainActor
private final class RimPicture {
    struct Tile { let frame: CGRect; let columns, rows: Axis; var x = 0, y = 0 }
    /// Where the pixels of a tile are, in one direction.
    struct Axis {
        let spots: [CGFloat], isSharp: Bool

        init(_ from: CGFloat, _ to: CGFloat, step: CGFloat?, scale: CGFloat) {
            isSharp = step == nil
            let count = max(1, Int(step.map { ceil((to - from) / $0) } ?? ((to - from) * scale).rounded())), size = (to - from) / CGFloat(count)
            // Stretched pixels start and stop exactly on the ends, so tiles that touch have the same light there.
            spots = step == nil ? (0..<count).map { from + (CGFloat($0) + 0.5) * size } : (0...count).map { from + CGFloat($0) * size }
        }
    }
    private struct Dot { let spot: Int32, place: Int32; let light: SIMD4<Float> }

    private(set) var tiles: [Tile] = []
    /// Short waves would leave dark wedges in the corners when the glow is deep and the outline short.
    private(set) var ripple: Float = 1
    private var dots: [Dot] = []
    private var width = 1, height = 1
    private static let fine = 4
    private let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    init?(_ stage: SceneStage) {
        let size = stage.size, short = min(size.width, size.height)
        guard size.width >= 8, size.height >= 8, stage.scale > 0 else { return nil }
        // Small previews get a thinner light, large displays a slightly thicker one.
        let unit = (short / 900).clamped(to: 0.22...1.35) * stage.textScale.clamped(to: 0.3...3)
        let notch = CGSize(width: stage.insets.left, height: stage.insets.top)
        // The glow on both sides of the housing must end before the glow of the left and right edges begins.
        let room = min(short / 2, max(short / 4, (size.width - notch.width) / 4 - 1))
        let sharp = min(ceil(5 * unit), floor(short / 6)), near = min(ceil(28 * unit), floor(room / 2)), far = min(ceil(112 * unit), floor(room))
        let fits = notch.width > 8 && notch.height > 4 && notch.width + far * 4 < size.width && notch.height + far < size.height
        let housing = fits ? CGRect(x: ((size.width - notch.width) / 2).rounded(), y: 0, width: notch.width.rounded(), height: notch.height.rounded()) : nil
        let outline = RimOutline(size: size, top: min(10, short * 0.06), bottom: min(4, short * 0.03), housing: housing)
        ripple = pow(min(1, 0.026 * outline.length / Float(far)), 2)
        cut(size: size, bands: (sharp, near, far), housing: housing, unit: unit, scale: stage.scale)
        fill(outline, tube: max(1, 2.4 * unit), softness: SIMD3(3.4, 11, 33) * Float(min(unit, far / 105)), scale: stage.scale)
    }

    /// Divides the area near the outline into tiles that do not overlap.
    private func cut(size: CGSize, bands: (CGFloat, CGFloat, CGFloat), housing: CGRect?, unit: CGFloat, scale: CGFloat) {
        let (sharp, near, far) = bands, w = size.width, h = size.height, long = max(16, (w + h) / 160)
        typealias Band = (from: CGFloat, to: CGFloat, step: CGFloat?)
        let small = 3.4 * unit, wide = 12 * unit
        let start: [Band] = [(0, sharp, nil), (sharp, near, small), (near, far, wide)]
        func end(_ all: CGFloat) -> [Band] { start.reversed().map { (all - $0.to, all - $0.from, $0.step) } }
        func add(_ columns: [Band], _ rows: [Band]) {
            for row in rows where row.to - row.from > 0.01 {
                for column in columns where column.to - column.from > 0.01 {
                    tiles.append(Tile(frame: CGRect(x: column.from, y: row.from, width: column.to - column.from, height: row.to - row.from),
                                      columns: Axis(column.from, column.to, step: column.step, scale: scale),
                                      rows: Axis(row.from, row.to, step: row.step, scale: scale)))
                }
            }
        }
        let sides = start + end(w), across: [Band] = [(far, w - far, long)]
        add(sides, start + [(far, h - far, long)] + end(h))
        add(across, end(h))
        guard let housing else { return add(across, start) }
        let l = housing.minX, r = housing.maxX, b = housing.maxY, bend = min(10, housing.width / 3)
        add([(far, l - far, long), (r + far, w - far, long)], start)
        let below: [Band] = [(b + sharp, b + near, small), (b + near, b + far, wide)]
        let beside: [Band] = [(l - far, l - near, wide), (l - near, l - sharp, small), (r + sharp, r + near, small), (r + near, r + far, wide)]
        add(beside, [(0, sharp, nil), (sharp, b + sharp, small)] + below)
        let edges: [Band] = [(l - sharp, l + bend, nil), (r - bend, r + sharp, nil)]
        add(edges, [(0, b + sharp, nil)] + below)
        add([(l + bend, r - bend, long)], [(b, b + sharp, nil)] + below)
    }

    /// Works out once how much light every pixel gets, and from where.
    private func fill(_ outline: RimOutline, tube: CGFloat, softness: SIMD3<Float>, scale: CGFloat) {
        let area = tiles.reduce(0) { $0 + $1.columns.spots.count * $1.rows.spots.count }
        width = max(256, Int(Double(area).squareRoot()), tiles.map(\.columns.spots.count).max() ?? 1)
        var x = 0, y = 0, shelf = 0
        for index in tiles.indices.sorted(by: { tiles[$0].rows.spots.count > tiles[$1].rows.spots.count }) {
            let tile = tiles[index]
            if x + tile.columns.spots.count > width { (x, y, shelf) = (0, y + shelf, 0) }
            (tiles[index].x, tiles[index].y) = (x, y)
            shelf = max(shelf, tile.rows.spots.count)
            x += tile.columns.spots.count
        }
        height = y + shelf
        let pixel = Float(1 / scale), melt = max(pixel, Float(tube) * 0.45), tube = Float(tube), places = Float(RimFlow.places * Self.fine)
        for tile in tiles {
            for (row, y) in tile.rows.spots.enumerated() {
                for (column, x) in tile.columns.spots.enumerated() {
                    let point = SIMD2(Float(x), Float(y)), depth = outline.depth(point)
                    let isInside = (depth / pixel + 0.5).clamped(to: 0...1)
                    guard isInside > 0 else { continue }
                    let glow = outline.glow(point, softness: softness)
                    // The hot middle has a soft inner edge, or it looks like a painted line.
                    let core = ((tube - depth) / melt + 0.5).clamped(to: 0...1)
                    let light = SIMD4(core + glow.light.x * 0.28, glow.light.y, max(0, glow.light.z - 0.008), isInside)
                    guard max(light.x, light.y, light.z) > 0.003 else { continue }
                    dots.append(Dot(spot: Int32((tile.y + row) * width + tile.x + column), place: Int32(glow.place * places) % Int32(places), light: light))
                }
            }
        }
    }

    func contentsRect(of tile: Tile) -> CGRect {
        func range(_ axis: Axis, _ from: Int) -> (CGFloat, CGFloat) {
            let half: CGFloat = axis.isSharp ? 0 : 0.5
            return (CGFloat(from) + half, CGFloat(axis.spots.count) - half * 2)
        }
        let (x, w) = range(tile.columns, tile.x), (y, h) = range(tile.rows, tile.y)
        return CGRect(x: x / CGFloat(width), y: y / CGFloat(height), width: w / CGFloat(width), height: h / CGFloat(height))
    }

    func paint(_ light: [RimFlow.Light]) -> CGImage? {
        let table = Self.smoothed(light), bytes = width * height * 4
        guard let data = CFDataCreateMutable(nil, bytes) else { return nil }
        CFDataSetLength(data, bytes)
        CFDataGetMutableBytePtr(data)?.withMemoryRebound(to: SIMD4<UInt8>.self, capacity: width * height) { pixels in
            table.withUnsafeBufferPointer { table in
                for dot in dots {
                    let here = table[Int(dot.place)]
                    let sum = here.tube * dot.light.x + here.near * dot.light.y + here.far * dot.light.z
                    // Like film: bright light goes to white, and nothing is ever cut off. Close to 1 - exp(-sum).
                    let shown = (1 - 1 / (1 + sum * (1 + sum * (0.5 + sum * 0.22)))) * dot.light.w
                    let color = SIMD4(shown.z, shown.y, shown.x, simd_reduce_max(shown))
                    // The simd calls are single instructions here. The standard conversions are many times slower.
                    pixels[Int(dot.spot)] = simd_uchar(simd_int(color * 255 + 0.5))
                }
            }
        }
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Fills in places between the ones that were worked out, so the light has no steps.
    private static func smoothed(_ light: [RimFlow.Light]) -> [RimFlow.Light] {
        let count = light.count
        return [RimFlow.Light](unsafeUninitializedCapacity: count * fine) { table, filled in
            for place in 0..<count {
                let a = light[place], b = light[(place + 1) & (count - 1)]
                for part in 0..<fine {
                    let mix = Float(part) / Float(fine)
                    let light = RimFlow.Light(tube: a.tube + (b.tube - a.tube) * mix, near: a.near + (b.near - a.near) * mix, far: a.far + (b.far - a.far) * mix)
                    table.initializeElement(at: place * fine + part, to: light)
                }
            }
            filled = count * fine
        }
    }
}
