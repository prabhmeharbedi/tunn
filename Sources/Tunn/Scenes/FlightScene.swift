import AppKit
import CoreText

/// The camera flies through the song. Words hang in deep space as dim colored shapes, turn white and sharp
/// when they are sung, and rush past the lens. Where nobody sings, the flight speeds up between lights.
@MainActor
final class FlightScene: LyricScene {
    let root = CALayer()
    /// Words are in real perspective here. Its origin is the camera, z points at the viewer.
    private let space = CALayer(), sky = CALayer(), horizon = CALayer()
    private var lamps: [CALayer] = []
    private var needles: [CGImage] = []
    private var lights: [FlightLight] = []
    private var stage: SceneStage?
    private var path = FlightPath(gates: [], unit: 1, size: .zero)
    private var tints: [NSColor] = []
    private var built: [Int: FlightGateLayer] = [:]
    /// Lights are this far apart along the way, in units of the reading distance.
    private static let lightGap = 0.26, lightCount = 34, farthest = 8.0

    init() {
        root.addSublayer(sky)
        root.addSublayer(space)
        sky.addSublayer(horizon)
        lamps = (0..<Self.lightCount).map { _ in CALayer() }
        lamps.forEach(sky.addSublayer)
    }

    func prepare(_ stage: SceneStage) {
        self.stage = stage
        built.values.forEach { $0.layer.removeFromSuperlayer() }
        built = [:]
        let area = stage.safeRect
        tints = [stage.palette.primary, stage.palette.secondary, stage.palette.accent].map(Self.lifted)
        needles = tints.compactMap(Self.needle)
        path = FlightPath(gates: FlightLayout.gates(stage), unit: max(1, Double(max(area.width, area.height)) * 0.9), size: area.size)
        [space, sky].forEach { $0.position = CGPoint(x: area.midX, y: area.midY) }
        lights = FlightLight.table(seed: stage.songID, reach: Double(max(area.width, area.height)))
        horizon.contents = Self.halo(tints[0])
        let side = max(area.width, area.height) * 1.1
        horizon.bounds.size = CGSize(width: side, height: side * 0.62)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, stage.safeRect.width > 1, stage.safeRect.height > 1 else { return root.isHidden = true }
        root.isHidden = false
        let calm = stage.reducesMotion
        let camera = calm ? path.stillCamera(at: moment.time) : path.camera(at: moment.time, push: moment.beat * 0.014)
        space.sublayerTransform = camera.lens
        let current = path.gateIndex(at: moment.time)
        keep(current: current, camera, stage)
        for (index, gate) in built {
            let place = path.gates[index]
            let ahead = (place.z - camera.z) / path.unit
            // A dim shape must not shine through the words in front of it.
            let hides = calm ? 0 : built.keys.filter { $0 < index }.map { shade(index, behind: $0, camera) }.max() ?? 0
            // The next line stays dark until this one is almost over, or their words would mix.
            let nears = calm ? 1 : 1 - Ease.inOut(((path.gates[place.gate.opening].z - camera.z) / path.unit - 3.6) / 0.7)
            let visible = calm ? path.stillStrength(of: index, at: moment.time) : 1
            gate.pose(x: place.x - camera.x, y: place.y - camera.y, distance: place.z - camera.z, ahead: ahead, turn: calm ? 0 : place.turn)
            gate.light(at: moment.time, ahead: ahead, strength: visible * (1 - hides) * nears, beat: calm ? 0 : moment.beat)
        }
        drawSky(camera, moment, calm: calm)
    }

    // MARK: Words

    /// Everything that can be seen is built at once, and one word that comes later is built per frame, so no frame has much to do.
    private func keep(current: Int, _ camera: FlightCamera, _ stage: SceneStage) {
        guard !path.gates.isEmpty else { return }
        let window = max(0, current - 1)...min(path.gates.count - 1, max(0, current) + 4)
        for index in Array(built.keys) where !window.contains(index) { built.removeValue(forKey: index)?.layer.removeFromSuperlayer() }
        var hasRoom = true
        for index in window {
            let place = path.gates[index], ahead = (place.z - camera.z) / path.unit
            guard ahead > 0.1, ahead < Self.farthest * 2 else { continue }
            let gate = built[index] ?? {
                let slip = path.crossing(index)
                let next = FlightGateLayer(place.gate, ink: stage.palette.ink, tint: tint(of: place.gate),
                                           passes: slip, design: stage.design, scale: stage.scale)
                space.addSublayer(next.layer)
                built[index] = next
                return next
            }()
            if ahead < Self.farthest, gate.finish(ahead: ahead) { hasRoom = false }
            if hasRoom, ahead < Self.farthest * 1.5 || camera.speed < path.unit * 0.5 { hasRoom = !gate.buildNext() }
        }
    }

    /// A line changes from one album color to the next on its way into the distance.
    private func tint(of gate: FlightGate) -> NSColor {
        let from = tints[gate.line % tints.count], to = tints[(gate.line + 1) % tints.count]
        return from.blended(withFraction: CGFloat(gate.phase) * 0.9, of: to) ?? from
    }

    /// 1 when a far gate is right behind the one being read.
    private func shade(_ index: Int, behind nearer: Int, _ camera: FlightCamera) -> Double {
        func spot(_ place: FlightPath.Place) -> (CGPoint, CGSize) {
            let at = camera.project(x: place.x - camera.x, y: place.y - camera.y, ahead: place.z - camera.z)
            return (at.point, CGSize(width: place.gate.size.width / at.depth, height: place.gate.size.height / at.depth))
        }
        let front = path.gates[nearer], distance = (front.z - camera.z) / path.unit
        guard distance > 0.4 else { return 0 }
        let (a, big) = spot(front), (b, small) = spot(path.gates[index])
        let apart = max(abs(a.x - b.x) / max(1, (big.width + small.width) / 2), abs(a.y - b.y) / max(1, (big.height + small.height) / 2))
        return (1 - Ease.inOut((Double(apart) - 1.0) / 0.18)) * Ease.inOut((distance - 0.45) / 0.4)
    }

    // MARK: Lights

    private func drawSky(_ camera: FlightCamera, _ moment: SceneMoment, calm: Bool) {
        let unit = path.unit, rush = Ease.inOut(camera.speed / (unit * 3))
        let far = path.lane(at: camera.z + unit * 7)
        let end = calm ? .zero : camera.project(x: far.x - camera.x, y: far.y - camera.y, ahead: unit * 7).point
        horizon.position = end
        horizon.opacity = Float(calm ? 0.16 : 0.12 + 0.12 * rush + 0.05 * moment.bass)
        var shown = Set<Int>()
        defer { for (slot, lamp) in lamps.enumerated() where !lamp.isHidden && !shown.contains(slot) { lamp.isHidden = true } }
        guard !calm, !lights.isEmpty, needles.count == 3 else { return }
        let gap = Self.lightGap * unit, first = Int((camera.z / gap).rounded(.up))
        // Like a photo with an open shutter: the faster the flight, the longer the light.
        let trail = unit * 0.4 + camera.speed * 0.65
        for number in first..<(first + Self.lightCount) {
            let slot = ((number % lamps.count) + lamps.count) % lamps.count, light = lights[((number % lights.count) + lights.count) % lights.count]
            let z = Double(number) * gap, near = z - camera.z, lane = path.lane(at: z), lamp = lamps[slot]
            guard near > unit * 0.16 else { continue }
            let x = lane.x + light.x - camera.x, y = lane.y + light.y - camera.y
            let head = camera.project(x: x, y: y, ahead: near), tail = camera.project(x: x, y: y, ahead: near + trail * light.length)
            guard head.depth > 0.1 else { continue }
            let depth = near / unit
            let fade = Ease.inOut((depth - 0.16) / 0.5) * (1 - Ease.inOut((depth - 3) / 5))
            let strength = fade * light.power * (0.05 + 0.95 * rush)
            guard strength > 0.01 else { continue }
            let dx = head.point.x - tail.point.x, dy = head.point.y - tail.point.y
            // Short bits would look like dust.
            let line = Ease.inOut(Double(hypot(dx, dy)) / (unit * 0.14) - 0.25)
            let thick = max(1.5, CGFloat(unit * 0.024 * light.width) / head.depth)
            shown.insert(slot)
            if lamp.isHidden { lamp.isHidden = false }
            lamp.contents = needles[light.tint]
            lamp.position = CGPoint(x: (head.point.x + tail.point.x) / 2, y: (head.point.y + tail.point.y) / 2)
            lamp.bounds.size = CGSize(width: hypot(dx, dy) + thick, height: thick)
            lamp.transform = CATransform3DMakeRotation(atan2(dy, dx), 0, 0, 1)
            lamp.opacity = Float(min(1, strength * line * (1 + 0.25 * moment.beat)))
        }
    }

    // MARK: Pictures

    /// Album colors can be dark or grey. In space they have to shine, but a grey must stay darker than the words being sung.
    private static func lifted(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .systemBlue
        let isGrey = rgb.saturationComponent < 0.12
        return NSColor(colorSpace: .sRGB, hue: rgb.hueComponent, saturation: isGrey ? rgb.saturationComponent : rgb.saturationComponent.clamped(to: 0.35...0.72),
                       brightness: isGrey ? 0.66 : max(0.95, rgb.brightnessComponent), alpha: 1)
    }

    /// A thin light with a white heart that is thickest at its near end.
    private static func needle(_ color: NSColor) -> CGImage? {
        let size = CGSize(width: 512, height: 24)
        return SceneText.draw(size, scale: 1) { context in
            context.setBlendMode(.plusLighter)
            for (tone, height, strength) in [(color, 1.0, 0.55), (color, 0.5, 0.6), (NSColor.white, 0.24, 0.85)] {
                context.saveGState()
                context.translateBy(x: size.width * 0.66, y: size.height / 2)
                for side in [-0.65, 0.33] {
                    context.saveGState()
                    context.clip(to: CGRect(x: side < 0 ? -size.width : 0, y: -size.height, width: size.width, height: size.height * 2))
                    context.scaleBy(x: size.width * abs(side), y: size.height / 2 * height)
                    glow(tone, strength: strength, in: context)
                    context.restoreGState()
                }
                context.restoreGState()
            }
        }
    }

    private static func halo(_ color: NSColor) -> CGImage? {
        SceneText.draw(CGSize(width: 512, height: 512), scale: 1) { context in
            context.translateBy(x: 256, y: 256)
            context.scaleBy(x: 256, y: 256)
            glow(color, strength: 0.5, in: context)
        }
    }

    private static func glow(_ color: NSColor, strength: CGFloat, in context: CGContext) {
        let stops: [CGFloat] = [0, 0.2, 0.4, 0.6, 0.8, 1]
        let colors = stops.map { color.withAlphaComponent(strength * pow(1 - $0, 2.2)).cgColor }
        guard let fade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: stops) else { return }
        context.drawRadialGradient(fade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    }
}

private struct FlightLight {
    let x, y, length, width, power: Double
    let tint: Int

    /// Lights run along three slow spirals around the way, so they read as trails and not as stars.
    static func table(seed: String, reach: Double) -> [FlightLight] {
        var random = SceneRandom(seed + "lights")
        return (0..<96).map { index in
            let strand = index % 3
            let angle = Double(strand) * 2.1 + Double(index) / 96 * .pi * 4 + random.next(-0.35...0.35)
            let radius = reach * random.next(0.5...0.95)
            return FlightLight(x: cos(angle) * radius, y: sin(angle) * radius * 0.72, length: random.next(0.5...1.5),
                               width: random.next(0.5...1.5), power: random.next(0.45...1), tint: strand)
        }
    }
}

private struct FlightCamera {
    var x = 0.0, y = 0.0, z = 0.0, speed = 0.0
    var lens = CATransform3DIdentity

    init(x: Double, y: Double, z: Double, speed: Double, yaw: Double, pitch: Double, roll: Double, unit: Double) {
        (self.x, self.y, self.z, self.speed) = (x, y, z, speed)
        var view = CATransform3DMakeRotation(yaw, 0, 1, 0)
        view = CATransform3DConcat(view, CATransform3DMakeRotation(-pitch, 1, 0, 0))
        view = CATransform3DConcat(view, CATransform3DMakeRotation(roll, 0, 0, 1))
        view = CATransform3DConcat(view, CATransform3DMakeTranslation(0, 0, unit))
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / unit
        lens = CATransform3DConcat(view, perspective)
    }

    /// Depth is 1 at reading distance, where things have their real size.
    func project(x: Double, y: Double, ahead: Double) -> (point: CGPoint, depth: CGFloat) {
        let z = -ahead, depth = max(0.02, x * lens.m14 + y * lens.m24 + z * lens.m34 + lens.m44)
        return (CGPoint(x: (x * lens.m11 + y * lens.m21 + z * lens.m31 + lens.m41) / depth,
                        y: (x * lens.m12 + y * lens.m22 + z * lens.m32 + lens.m42) / depth), depth)
    }
}

/// Where the camera is at any time. Worked out once for the whole song.
private struct FlightPath {
    struct Place { let gate: FlightGate; let x, y, z, turn: Double }
    private struct Stop { let from, until, z, x, y, speed: Double }
    /// Speeds up, cruises and slows down. All edges are smooth, so there is never a jerk.
    private struct Leg {
        let start, length, z, enter, cruise, leave, rise, fall: Double
        var distance: Double { (enter + cruise) / 2 * rise + cruise * (length - rise - fall) + (cruise + leave) / 2 * fall }
        func travelled(_ time: Double) -> Double {
            func eased(_ x: Double) -> Double { x * x * x - x * x * x * x / 2 }
            if time < 0 { return time * enter }
            if time < rise { return enter * time + (cruise - enter) * rise * eased(time / rise) }
            if time <= length - fall { return (enter + cruise) / 2 * rise + cruise * (time - rise) }
            let left = max(0, length - time)
            return distance - leave * left - (cruise - leave) * fall * eased(left / fall)
        }
    }

    private(set) var places: [Place] = []
    private var stops: [Stop] = [], legs: [Leg] = []
    let unit: Double
    private let width, height: Double
    var gates: [Place] { places }
    /// Distances are in reading distances: from word to word, from line to line, and how fast a long flight is per second.
    private static let step = 1.25, lineStep = 2.3, cruise = 4.4, arrives = 1.12, drift = 0.2

    init(gates: [FlightGate], unit: Double, size: CGSize) {
        self.unit = unit
        (width, height) = (size.width, size.height)
        let cruise = Self.cruise * unit
        guard let first = gates.first else {
            legs = [Leg(start: 0, length: 1e7, z: 0, enter: cruise * 0.6, cruise: cruise * 0.6, leave: cruise * 0.6, rise: 1, fall: 1)]
            return
        }
        var random = SceneRandom(gates.map(\.key).joined()), x = 0.0, y = 0.0, z = 0.0, enter = cruise
        var start = min(0, first.start - 6), climb = 0.0
        for (index, gate) in gates.enumerated() {
            let before = index > 0 ? gates[index - 1] : nil, next = index + 1 < gates.count ? gates[index + 1] : nil
            let into = before.map { Self.flight(from: $0, to: gate, before: next) } ?? 0.2
            let arrival = max(start + 0.02, gate.start + into * 0.46)
            let until = max(arrival + 0.01, next.map { Self.leaves(gate, for: $0, flight: Self.flight(from: gate, to: $0, before: index + 2 < gates.count ? gates[index + 2] : nil)) } ?? gate.end + 0.7)
            let isBreak = before.map { Self.isBreak($0, gate) } ?? true
            let step = (isBreak ? Self.lineStep : Self.step) * unit, length = arrival - start
            // Fast words keep the camera rolling, long ones let it hover.
            let speed = min(0.3 * Self.step / max(0.05, (next?.start ?? gate.end + 1) - gate.start), Self.drift / (until - arrival)) * unit
            let rise = min(length * 0.45, 1), fall = min(length * 0.55, 1.7)
            let needed = (step - enter / 2 * rise - speed / 2 * fall) / max(0.001, length - (rise + fall) / 2)
            let leg = Leg(start: start, length: length, z: z, enter: enter, cruise: before == nil ? cruise : isBreak ? max(needed, cruise) : max(needed, 0), leave: speed, rise: rise, fall: fall)
            legs.append(leg)
            z += leg.distance
            let bend = Self.bend(gate, index)
            if let before {
                // The next word hangs clear of this one, and the one after it clear of both: a line runs off to its vanishing point.
                let a = Double(before.size.height) / 2, b = Double(gate.size.height) / 2
                let depth = min(4.2, 1 + leg.distance / unit)
let clear = max((a * depth + b) * 1.16, min((a + b) * (height > width ? 3.4 : 2.7), height * 1.02))
                // Seen from the word before, this one and the one in front of it must not touch either.
                let far = 0.92 + 2 * Self.step, ratio = far / (far - Self.step)
                let apart = isBreak ? 0 : (ratio - 1) * (climb - height * 0.15) + (a * ratio + b) * 1.26
                climb = max(clear, min(apart, height * 1.25))
                y += bend.dy * climb
                x += bend.dx * random.next(0.2...0.36) * width
            }
            // The camera flies a little to the side of the word, where the rest of the line is.
            let look = next.map { Self.bend($0, index + 1) } ?? bend
            stops.append(Stop(from: arrival, until: until, z: z, x: x + look.dx * width * 0.045, y: y + look.dy * height * 0.15, speed: speed))
            places.append(Place(gate: gate, x: x, y: y, z: z + Self.arrives * unit, turn: -bend.dx * random.next(0.1...0.2)))
            z += speed * (until - arrival)
            (start, enter) = (until, speed)
        }
        legs.append(Leg(start: start, length: 1e7, z: z, enter: enter, cruise: cruise * 0.7, leave: cruise * 0.7, rise: 1.4, fall: 1))
    }

    /// One line dives, the next one climbs, and left and right take turns more slowly.
    private static func bend(_ gate: FlightGate, _ index: Int) -> (dx: Double, dy: Double) {
        ((gate.line / 2 + gate.line) % 2 == 0 ? 1 : -1, gate.line % 2 == 0 ? 1 : -1)
    }

    private static func isBreak(_ a: FlightGate, _ b: FlightGate) -> Bool { a.line != b.line || b.start - a.end > 1.2 }

    /// How long the way between two words takes. Never more than the shorter of the two has to give.
    private static func flight(from a: FlightGate, to b: FlightGate, before next: FlightGate?) -> Double {
        let room = min(b.start - a.start, (next?.start ?? b.end) - b.start)
        return (room * 0.68).clamped(to: 0.12...(isBreak(a, b) ? 0.62 : 0.5))
    }

    /// Words stay until the next ones are due. Before a long pause the camera leaves early and has a long flight.
    private static func leaves(_ gate: FlightGate, for next: FlightGate, flight: Double) -> Double {
        let late = next.start - flight * 0.54
        return next.start - gate.end > 1.2 ? min(late, gate.end + 0.35) : late
    }

    /// The gate being read, or the last one that was. The first before the song has words.
    func gateIndex(at time: Double) -> Int { max(0, stops.lastIndex { $0.from - 0.25 <= time } ?? 0) }

    private func distance(at time: Double) -> Double {
        guard let index = legs.lastIndex(where: { $0.start <= time }) else { return legs.first.map { $0.z + $0.travelled(time - $0.start) } ?? 0 }
        if index < stops.count, time >= stops[index].from { return stops[index].z + stops[index].speed * (time - stops[index].from) }
        return legs[index].z + legs[index].travelled(time - legs[index].start)
    }

    /// The middle of the way at a distance from the start, and how much it is under way between two gates.
    func lane(at z: Double) -> (x: Double, y: Double, flying: Double) {
        let after = stops.firstIndex { $0.z > z } ?? stops.count
        let from = after > 0 ? stops[after - 1] : nil, to = after < stops.count ? stops[after] : nil
        let begin = from.map { $0.z + $0.speed * ($0.until - $0.from) } ?? -.infinity, end = to?.z ?? .infinity
        guard z > begin, let anchor = from ?? to else { return (from?.x ?? sin(z / unit * 0.4) * width * 0.3, from?.y ?? 0, 0) }
        let mix = from == nil || to == nil ? 0 : Ease.inOut((z - begin) / max(1, end - begin))
        let room = min(z - begin, end - z) / unit
        // A long flight sways from side to side.
        let sway = Ease.inOut(room / 6), wave = z / unit
        return (anchor.x + ((to?.x ?? anchor.x) - anchor.x) * mix + sin(wave * 0.42) * width * 0.55 * sway,
                anchor.y + ((to?.y ?? anchor.y) - anchor.y) * mix + sin(wave * 0.31) * height * 0.35 * sway, Ease.inOut(room / 1.2))
    }

    /// Where the camera goes through the plane of a gate, measured from its middle.
    func crossing(_ index: Int) -> CGPoint {
        let place = places[index], lane = lane(at: place.z)
        return CGPoint(x: lane.x - place.x, y: lane.y - place.y)
    }

    func camera(at time: Double, push: Double) -> FlightCamera {
        let z = distance(at: time) + push * unit, here = lane(at: z), soon = lane(at: z + unit * 1.5)
        let speed = (distance(at: time + 0.01) - distance(at: time - 0.01)) / 0.02
        let yaw = atan2(soon.x - here.x, unit * 1.5) * 0.62 * here.flying, pitch = atan2(soon.y - here.y, unit * 1.5) * 0.55 * here.flying
        return FlightCamera(x: here.x, y: here.y, z: z, speed: speed, yaw: yaw + sin(time * 0.5) * 0.022, pitch: pitch + cos(time * 0.37) * 0.014,
                            roll: -yaw * 0.28 + sin(time * 0.33) * 0.012, unit: unit)
    }

    func stillCamera(at time: Double) -> FlightCamera {
        guard !stops.isEmpty else { return FlightCamera(x: 0, y: 0, z: 0, speed: 0, yaw: 0, pitch: 0, roll: 0, unit: unit) }
        let index = places.lastIndex { $0.gate.start - 0.1 <= time } ?? 0, place = places[index]
        return FlightCamera(x: place.x, y: place.y, z: place.z - unit, speed: 0, yaw: 0, pitch: 0, roll: 0, unit: unit)
    }

    /// Without motion, words fade in and out in place, one group at a time.
    func stillStrength(of index: Int, at time: Double) -> Double {
        let begins = places[index].gate.start - 0.1, next = index + 1 < places.count ? places[index + 1].gate.start - 0.1 : .infinity
        let ends = min(places[index].gate.end + 0.7, next)
        return Ease.inOut(Ease.span(time, from: begins, lasting: 0.08)) * (1 - Ease.inOut(Ease.span(time, from: ends - 0.08, lasting: 0.08)))
    }
}

/// A few words that hang together at the same depth and are read in one glance.
private struct FlightGate {
    struct Item { let word: SceneWord; let center: CGPoint; let font, width: CGFloat }
    let items: [Item]
    let size: CGSize
    let line: Int
    /// 0 for the first group of a line, 1 for the last.
    let phase: Double
    /// The first group of its line.
    var opening = 0
    let start, end: Double
    var key: String { items.map(\.word.text).joined() + "|" }
}

@MainActor
private enum FlightLayout {
    private struct Measured { let word: SceneWord; let width, up, down, top, bottom: CGFloat }
    private static let most = 6
    private static let gap: CGFloat = 0.24, leading: CGFloat = 0.17, probe: CGFloat = 100

    static func gates(_ stage: SceneStage) -> [FlightGate] {
        let area = stage.safeRect
        guard area.width > 1, area.height > 1 else { return [] }
        let box = CGSize(width: area.width * (area.height > area.width ? 0.76 : 0.74), height: min(area.height * (stage.reducesMotion ? 0.5 : 0.35), area.width * 0.5)), font = SceneText.font(size: probe, weight: .bold, design: stage.design)
        let gates = stage.lines.enumerated().flatMap { number, line -> [FlightGate] in
            let words = line.words.filter { !$0.text.isEmpty }
            let groups = groups(words, until: line.end, glance: stage.reducesMotion ? 1.2 : 0.4), last = Double(max(1, groups.count - 1))
            return groups.enumerated().compactMap { gate($1, line: number, phase: Double($0) / last, font: font, box: box, stage: stage) }
        }
        var ready: [FlightGate] = []
        for var gate in gates.sorted(by: { $0.start < $1.start }) {
            gate.opening = ready.last.map { $0.line == gate.line ? $0.opening : ready.count } ?? 0
            ready.append(gate)
        }
        return ready
    }

    /// A group is sung for at least `glance`, or nobody could read it. Without motion that is longer, so the picture changes less often.
    private static func groups(_ words: [SceneWord], until end: Double, glance: Double) -> [[SceneWord]] {
        var groups: [[SceneWord]] = []
        var open: [SceneWord] = []
        for (index, word) in words.enumerated() {
            open.append(word)
            let next = index + 1 < words.count ? words[index + 1].start : end
            guard next - (open.first?.start ?? next) >= glance || open.count >= most else { continue }
            groups.append(open)
            open = []
        }
        guard !open.isEmpty else { return groups }
        // A short rest joins the group before it if there is room.
        if let last = groups.last, last.count + open.count <= most { groups[groups.count - 1] = last + open } else { groups.append(open) }
        return groups
    }

    private static func gate(_ words: [SceneWord], line: Int, phase: Double, font: NSFont, box: CGSize, stage: SceneStage) -> FlightGate? {
        guard let first = words.first, let last = words.last else { return nil }
        let measured = words.map { measure($0, font: font) }
        let isRightToLeft = words.contains { $0.text.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) } }
        // Tries every way to break the words into rows and takes the one that fills the picture best.
        let best = (0..<(1 << (words.count - 1))).map { mask in rows(measured, mask: mask, box: box) }.max { $0.score < $1.score }
        guard let best else { return nil }
        let grow = min(stage.textScale, 1.25), total = best.height * grow
        var items: [FlightGate.Item] = [], y = -total / 2, widest: CGFloat = 0
        for (row, raw) in zip(best.rows, best.sizes) {
            // The row keeps its width: smaller letters, each with the room it really takes.
            let loose = spread(raw * grow, design: stage.design)
            let size = raw * grow / loose, top = row.map(\.top).max() ?? 0.7, bottom = row.map(\.bottom).max() ?? 0
            let width = (row.map(\.width).reduce(0, +) + gap * CGFloat(row.count - 1)) * size * loose, baseline = y + top * size
            widest = max(widest, width)
            var x = -width / 2
            for item in isRightToLeft ? row.reversed() : row {
                items.append(.init(word: item.word, center: CGPoint(x: x + item.width * size * loose / 2, y: baseline + (item.down - item.up) * size / 2), font: size, width: item.width * size * loose))
                x += (item.width + gap) * size * loose
            }
            y += (top + bottom + leading) * size
        }
        return FlightGate(items: items, size: CGSize(width: widest, height: total), line: line, phase: phase, start: first.start, end: max(last.end, first.start + 0.05))
    }

    /// Rows get the same width where that is possible, like a title on a poster.
    private static func rows(_ words: [Measured], mask: Int, box: CGSize) -> (rows: [[Measured]], sizes: [CGFloat], height: CGFloat, score: CGFloat) {
        var rows: [[Measured]] = [[]]
        for (index, word) in words.enumerated() {
            rows[rows.count - 1].append(word)
            if mask & (1 << index) != 0 { rows.append([]) }
        }
        rows = rows.filter { !$0.isEmpty }
        let widths = rows.map { max(0.05, $0.map(\.width).reduce(0, +) + gap * CGFloat($0.count - 1)) }
        let fitted = widths.map { box.width / $0 }, smallest = fitted.min() ?? 1
        let sizes = fitted.map { min($0, smallest * 1.55) }
        let tall = zip(rows, sizes).map { row, size in ((row.map(\.top).max() ?? 0.7) + (row.map(\.bottom).max() ?? 0) + leading) * size }.reduce(0, +)
        let fit = min(1, box.height / max(1, tall)), final = sizes.map { $0 * fit }
        let mean = final.reduce(0, +) / CGFloat(max(1, final.count))
        // A very short row next to a long one looks lost.
        let lengths = zip(widths, final).map { $0 * $1 }, even = (lengths.min() ?? 1) / max(1, lengths.max() ?? 1)
        return (rows, final, tall * fit - leading * (final.last ?? 0), ((final.min() ?? 0) + mean * 0.35) * (0.6 + 0.4 * even))
    }

    /// Letters stand further apart at small sizes, so small rows are wider than the big probe says.
    private static func spread(_ size: CGFloat, design: NSFontDescriptor.SystemDesign) -> CGFloat {
        let text = "Handglove", font = SceneText.font(size: max(1, size), weight: .bold, design: design), large = SceneText.font(size: probe, weight: .bold, design: design)
        return max(1, SceneText.width(text, font: font) / max(1, size) / max(0.01, SceneText.width(text, font: large) / probe))
    }

    private static func measure(_ word: SceneWord, font: NSFont) -> Measured {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: word.text, attributes: [.font: font]))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil)), ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let isEmpty = ink.isNull || ink.isInfinite
        let top = isEmpty ? ascent : ink.maxY, bottom = isEmpty ? descent : max(0, -ink.minY)
        return Measured(word: word, width: max(1, width) / probe, up: max(ascent, top) / probe, down: max(descent, bottom) / probe,
                        top: max(0.5, top / probe), bottom: bottom / probe)
    }
}

/// The pictures of one gate: far off a dim colored shape, then sharp and white, then a streak.
@MainActor
private final class FlightGateLayer {
    private struct Part {
        let item: FlightGate.Item
        let ghost = CALayer(), glow = CALayer()
        var ink: FlightInk?
    }
    let layer = CALayer()
    private let gate: FlightGate, ink: NSColor, tint: NSColor, passes: CGPoint, design: NSFontDescriptor.SystemDesign, scale: CGFloat
    private let streak = CALayer()
    private var parts: [Part] = [], made = 0, smear: CGImage?

    init(_ gate: FlightGate, ink: NSColor, tint: NSColor, passes: CGPoint, design: NSFontDescriptor.SystemDesign, scale: CGFloat) {
        (self.gate, self.ink, self.tint, self.passes, self.design, self.scale) = (gate, ink, tint, passes, design, scale)
        layer.allowsGroupOpacity = false
        layer.isHidden = true
        streak.isHidden = true
        layer.addSublayer(streak)
    }

    /// Each round of the streak adds the picture so far once more, a little bigger. Five rounds look like 32 pictures.
    private static let rounds = 5

    /// Far off only the dim shapes are seen, sharp words are needed on arrival, and the streak when the camera is about to pass.
    /// True if something had to be drawn.
    func finish(ahead: Double) -> Bool {
        let count = gate.items.count
        let needed = ahead < 0.96 ? count * 2 + Self.rounds + 1 : ahead < 3.2 ? count * 2 : count
        guard made < needed else { return false }
        while made < needed, buildNext() {}
        return true
    }

    /// Draws one more picture: first the dim shapes, then the sharp words, then the streak. False if all is done.
    func buildNext() -> Bool {
        let count = gate.items.count, step = made
        guard step <= count * 2 + Self.rounds else { return false }
        made += 1
        if step < count { addShape(gate.items[step]) } else if step < count * 2 { addInk(step - count) } else { smearMore(step - count * 2) }
        return true
    }

    private func addShape(_ item: FlightGate.Item) {
        let font = SceneText.font(size: item.font, weight: .bold, design: design), small = min(scale, max(0.1, scale * 0.6), 420 / max(1, item.font))
        let part = Part(item: item)
        for (shape, softness, detail) in [(part.glow, 0.26, small * 0.6), (part.ghost, 0, small)] {
            guard let picture = SceneText.picture(item.word.text, font: font, color: tint, softness: item.font * softness, scale: detail) else { continue }
            shape.bounds.size = CGSize(width: picture.size.width + picture.padding * 2, height: picture.size.height + picture.padding * 2)
            shape.contents = picture.soft
            shape.position = item.center
        }
        layer.insertSublayer(part.glow, at: 0)
        layer.addSublayer(part.ghost)
        parts.append(part)
    }

    private func addInk(_ index: Int) {
        guard parts.indices.contains(index) else { return }
        let item = parts[index].item, font = SceneText.font(size: item.font, weight: .bold, design: design)
        // Very large words are drawn a little coarser, or one of them would hold up a frame on a 5K screen.
        let sharpness = min(scale, sqrt(1_100_000 / max(1, item.font * item.width * 1.6)))
        guard let word = FlightInk(item.word.text, font: font, color: ink, scale: sharpness) else { return }
        word.layer.position = item.center
        layer.addSublayer(word.layer)
        parts[index].ink = word
    }

    /// The words smeared away from the point where the camera flies through, as a slow shutter would see them.
    private func smearMore(_ round: Int) {
        let reach: CGFloat = 0.34, room = gate.items.map(\.font).max() ?? 0
        let frame = CGRect(x: -gate.size.width / 2, y: -gate.size.height / 2, width: gate.size.width, height: gate.size.height).insetBy(dx: -room * 0.3, dy: -room * 0.3)
        func moved(_ rect: CGRect, _ zoom: CGFloat) -> CGRect {
            let x = passes.x + (rect.minX - passes.x) * zoom, y = passes.y + (rect.minY - passes.y) * zoom
            return CGRect(x: x, y: y, width: rect.width * zoom, height: rect.height * zoom)
        }
        let canvas = frame.union(moved(frame, 1 + reach)), small = min(scale, 400 / max(1, canvas.width, canvas.height))
        func flipped(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX - canvas.minX, y: canvas.maxY - rect.maxY, width: rect.width, height: rect.height) }
        let color = tint.blended(withFraction: 0.45, of: ink) ?? ink
        guard round > 0 else {
            streak.frame = canvas
            smear = SceneText.draw(canvas.size, scale: small) { context in
                for item in gate.items {
                    guard let picture = SceneText.picture(item.word.text, font: SceneText.font(size: item.font, weight: .bold, design: design), color: color,
                                                          softness: item.font * 0.03, scale: small) else { continue }
                    let size = CGSize(width: picture.size.width + picture.padding * 2, height: picture.size.height + picture.padding * 2)
                    context.draw(picture.soft, in: flipped(CGRect(x: item.center.x - size.width / 2, y: item.center.y - size.height / 2, width: size.width, height: size.height)))
                }
            }
            return
        }
        guard let last = smear else { return }
        let zoom = 1 + reach * CGFloat(1 << (round - 1)) / CGFloat((1 << Self.rounds) - 1)
        smear = SceneText.draw(canvas.size, scale: small) { context in
            context.setBlendMode(.plusLighter)
            context.setAlpha(0.58)
            context.draw(last, in: CGRect(origin: .zero, size: canvas.size))
            context.setAlpha(0.47)
            context.draw(last, in: flipped(moved(canvas, zoom)))
        }
        if round == Self.rounds { (streak.contents, smear) = (smear, nil) }
    }

    func pose(x: Double, y: Double, distance: Double, ahead: Double, turn: Double) {
        layer.isHidden = ahead < 0.16 || ahead > 8
        guard !layer.isHidden else { return }
        layer.position = CGPoint(x: x, y: y)
        layer.zPosition = -distance
        layer.transform = CATransform3DMakeRotation(turn, 0, 1, 0)
    }

    func light(at time: Double, ahead: Double, strength: Double, beat: Double) {
        guard !layer.isHidden else { return }
        let solid = Ease.inOut((ahead - 0.32) / 0.32) * strength
        let far = 0.3 + 0.62 * pow(1 - ((ahead - 1.1) / 5).clamped(to: 0...1), 2), haze = 1 - Ease.inOut((ahead - 4.5) / 3)
        for part in parts {
            let word = part.item.word, length = max(0.12, word.end - word.start)
            let shown = Ease.span(time, from: word.start - 0.07, lasting: min(0.42, max(0.14, length))), sung = Ease.inOut(shown)
            let over = Ease.inOut(Ease.span(time, from: word.end, lasting: 0.35)), isLast = word == parts.last?.item.word
            part.ghost.opacity = Float(far * haze * (1 - sung) * solid)
            part.ink?.reveal(shown)
            part.ink?.layer.opacity = Float(solid * (1 - (isLast ? 0 : 0.34) * over))
            part.glow.opacity = Float(solid * sung * (0.5 + 0.2 * beat) * (1 - (isLast ? 0.4 : 0.8) * over))
        }
        let blur = Ease.inOut((0.9 - ahead) / 0.2) * Ease.inOut((ahead - 0.16) / 0.3) * strength
        streak.isHidden = blur < 0.01
        streak.opacity = Float(blur)
    }
}

/// Like `InkWord`, but the blur is drawn with few pixels, so a word can be made between two frames.
@MainActor
private final class FlightInk {
    let layer = CALayer()
    private let sharp = CALayer(), soft = CALayer(), sharpMask = CAGradientLayer(), softMask = CAGradientLayer()
    private let isRightToLeft: Bool
    private var shown = -1.0

    init?(_ text: String, font: NSFont, color: NSColor, scale: CGFloat) {
        let detail = min(scale, max(0.1, 90 / font.pointSize))
        guard let clear = SceneText.picture(text, font: font, color: color, softness: 0, scale: scale),
              let blurred = SceneText.picture(text, font: font, color: color, softness: font.pointSize * 0.13, scale: detail) else { return nil }
        isRightToLeft = clear.isRightToLeft
        layer.bounds.size = clear.size
        for (part, image, padding, mask) in [(soft, blurred.soft, blurred.padding, softMask), (sharp, clear.sharp, clear.padding, sharpMask)] {
            part.frame = layer.bounds.insetBy(dx: -padding, dy: -padding)
            part.contents = image
            mask.frame = part.bounds
            mask.startPoint = CGPoint(x: isRightToLeft ? 1 : 0, y: 0.5)
            mask.endPoint = CGPoint(x: isRightToLeft ? 0 : 1, y: 0.5)
            mask.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
            layer.addSublayer(part)
        }
        reveal(0)
    }

    /// 0 is not there yet, 1 is sharp from end to end.
    func reveal(_ amount: Double) {
        guard amount != shown else { return }
        shown = amount
        layer.isHidden = amount <= 0
        let isDone = amount >= 1, edge = 0.34, front = amount * (1 + edge * 2)
        soft.isHidden = isDone
        sharp.mask = isDone ? nil : sharpMask
        soft.mask = isDone ? nil : softMask
        guard amount > 0, !isDone else { return }
        sharpMask.locations = [NSNumber(value: front - edge * 2), NSNumber(value: front - edge)]
        softMask.locations = [NSNumber(value: front - edge), NSNumber(value: front)]
        soft.opacity = Float(1 - Ease.inOut((amount - 0.7) / 0.3))
    }
}
