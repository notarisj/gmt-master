import Foundation
import simd

/// What the window shows of the watch.
enum WatchView: String, CaseIterable, Identifiable {
    case outside, movement, exploded

    var id: Self { self }

    var name: String {
        switch self {
        case .outside: String(localized: "Outside")
        case .movement: String(localized: "Movement")
        case .exploded: String(localized: "Exploded")
        }
    }
}

/// Where someone has turned the watch to and how close they are, in its window.
struct WatchOrbit {
    /// What there is to look at, and from where at first.
    private struct Stage {
        var yaw: Double
        var pitch: Double
        /// What the camera goes round, in the watch's own space.
        var middle: SIMD3<Double>
        /// How much of it there is, across and up, in metres.
        var size: SIMD2<Double>
        /// How far off the middle someone may look, in metres.
        var reach: Double
        /// How far the studio is turned, in degrees.
        var light = 0.0
        /// How much further, once the back faces this way.
        var lightBehind = 0.0
        var zooms: ClosedRange<Double>

        /// The watch and its bracelet, a little to one side, so that it reads as a solid thing at first sight. From there all
        /// of it fits, whichever way it is turned.
        static let outside = Stage(yaw: 24, pitch: 10, middle: [0, 0, -0.022], size: SIMD2(repeating: 0.4 * Framing.halfView),
                                   reach: 0.036, zooms: 0.8...2.9)
        /// The case from behind, without its bracelet.
        static let movement = Stage(yaw: 196, pitch: 12, middle: [0.001, -0.002, -0.005], size: [0.062, 0.062], reach: 0.018,
                                    lightBehind: 75, zooms: 0.7...6)

        /// The same from the front, to look through the dial.
        static let movementFront = Stage(yaw: 20, pitch: 10, middle: movement.middle, size: movement.size, reach: movement.reach,
                                         lightBehind: movement.lightBehind, zooms: movement.zooms)

        /// The layers in a row, from side to side or, where there's more room that way, from top to bottom.
        /// - Parameter spacing: how far apart they are, 1 being the usual.
        static func exploded(aspect: Double, spacing: Double) -> Stage {
            let isWide = aspect >= 1
            let angle = (isWide ? 60 : 55) * Double.pi / 180
            // Half the row across the view and away from it, half of the glass and of the back, and what of the view they may
            // fill for each metre away.
            let length = Layers.spread * spacing, glass = 0.008, back = 0.016
            let across = length / 2 * sin(angle), away = length / 2 * cos(angle)
            let room = Framing.halfView * (isWide ? aspect * 0.93 : 0.8)
            // The nearer end looks larger. Both are as far from their edge if the camera goes round a place this much nearer
            // to it.
            let nearer = (room * away + (glass - back) / 2) / sin(angle)
            let distance = max((across + glass - nearer * sin(angle)) / room, 0.042 / Framing.halfView,
                               0.028 / (Framing.halfView * aspect)) + away - nearer * cos(angle)
            return Stage(yaw: isWide ? 60 : 0, pitch: isWide ? 9 : 55, middle: [0, 0, Layers.centre * spacing + nearer],
                         size: [0, distance * 2 * Framing.halfView], reach: 0.04 + 0.05 * spacing,
                         light: isWide ? 0 : 150, zooms: 0.7...6)
        }

        static func of(_ view: WatchView, aspect: Double, spacing: Double, isThroughDial: Bool) -> Stage {
            switch view {
            case .outside: outside
            case .movement: isThroughDial ? movementFront : movement
            case .exploded: exploded(aspect: aspect, spacing: spacing)
            }
        }
    }

    private var view = WatchView.outside
    /// Whether the movement is seen through the dial.
    var isThroughDial = false
    private var aspect = 1.0
    private var spacing = 1.0
    /// The one it comes from, the one it goes to, and how far it has gone.
    private var from = Stage.outside
    private var to = Stage.outside
    private var part = 1.0
    /// How it is now, on the way from one to the other.
    private var stage: Stage {
        var stage = to
        stage.middle = simd_mix(from.middle, to.middle, SIMD3(repeating: part))
        stage.size = simd_mix(from.size, to.size, SIMD2(repeating: part))
        stage.light = from.light + (to.light - from.light) * part
        stage.lightBehind = from.lightBehind + (to.lightBehind - from.lightBehind) * part
        return stage
    }

    private(set) var yaw = Stage.outside.yaw
    private(set) var pitch = Stage.outside.pitch
    /// 1 shows all of the watch.
    private(set) var zoom = 1.0
    /// How far the camera has moved right and up from the middle, in metres.
    private var offset = SIMD2<Double>.zero
    /// Degrees a second, while the watch is still turning after a drag.
    private var spin = SIMD2<Double>.zero
    private var journey: Journey?

    /// A move that takes a moment.
    private struct Journey {
        var from: (yaw: Double, pitch: Double, zoom: Double, offset: SIMD2<Double>)
        var to: (yaw: Double, pitch: Double, zoom: Double, offset: SIMD2<Double>)
        var part: Double
        var elapsed = 0.0
        var duration: Double
    }

    /// Whether another frame would look different.
    var isMoving: Bool { journey != nil || spin != .zero }

    // MARK: - Turning

    /// - Parameter degrees: to the right and up, the way the front of the watch goes.
    mutating func turn(by degrees: SIMD2<Double>) {
        journey = nil
        spin = .zero
        rotate(by: degrees)
    }

    /// Lets go of the watch while it's turning.
    mutating func release(at speed: SIMD2<Double>) {
        spin = simd_length(speed) > 20 ? simd_clamp(speed, [-540, -540], [540, 540]) : .zero
    }

    /// Stops it where it is.
    mutating func hold() {
        spin = .zero
        journey = nil
    }

    private mutating func rotate(by degrees: SIMD2<Double>) {
        yaw -= degrees.x
        pitch = min(max(pitch - degrees.y, -85), 85)
    }

    // MARK: - Zooming

    /// - Parameter point: what stays where it is, from -1 to 1 across and up the view.
    mutating func zoom(by factor: Double, about point: SIMD2<Double> = .zero, aspect: Double) {
        journey = nil
        let before = halfSize(aspect: aspect)
        zoom = clamped(zoom * factor)
        offset = clamped(offset + point * (before - halfSize(aspect: aspect)), zoom: zoom)
    }

    /// In steps, from the menu.
    mutating func step(by factor: Double, takesTime: Bool) {
        let zoom = clamped((journey?.to.zoom ?? zoom) * factor)
        travel(to: (yaw, pitch, zoom, clamped(offset, zoom: zoom)), over: takesTime ? 0.25 : 0)
    }

    mutating func reset(takesTime: Bool) { show(view, over: takesTime ? 0.7 : 0) }

    /// Turns the front this way, unless it already is.
    mutating func faceFront(over duration: Double) {
        if cos(yaw * .pi / 180) <= 0 { show(view, over: duration) }
    }

    private mutating func rest(over duration: Double) {
        // The shorter way round.
        let turn = (to.yaw - yaw).remainder(dividingBy: 360)
        travel(to: (yaw + turn, to.pitch, 1, .zero), over: duration)
    }

    /// Goes to look at something else.
    mutating func show(_ view: WatchView, over duration: Double) {
        // From wherever it is on the way to the last.
        from = stage
        to = .of(view, aspect: aspect, spacing: spacing, isThroughDial: isThroughDial)
        part = 0
        self.view = view
        rest(over: duration)
    }

    /// Call when the window has another shape, or the layers another distance. A row of them lies along the window's longer side.
    mutating func fit(aspect: Double, spacing: Double, takesTime: Bool) {
        guard self.aspect != aspect || self.spacing != spacing else { return }
        self.spacing = spacing
        let hasTurned = (self.aspect >= 1) != (aspect >= 1)
        self.aspect = aspect
        guard view == .exploded else { return }
        if hasTurned {
            show(view, over: takesTime ? 0.7 : 0)
        } else {
            to = .exploded(aspect: aspect, spacing: spacing)
        }
    }

    private func clamped(_ zoom: Double) -> Double { min(max(zoom, to.zooms.lowerBound), to.zooms.upperBound) }

    /// There's nothing to look for off the middle until some of the watch is outside the window.
    private func clamped(_ offset: SIMD2<Double>, zoom: Double) -> SIMD2<Double> {
        let limit = to.reach * max(0, 1 - 1 / zoom) * 1.4
        return simd_clamp(offset, [-limit, -limit], [limit, limit])
    }

    // MARK: - Time

    private mutating func travel(to end: (Double, Double, Double, SIMD2<Double>), over duration: Double) {
        spin = .zero
        guard duration > 0 else {
            (yaw, pitch, zoom, offset) = end
            journey = nil
            part = 1
            return
        }
        journey = Journey(from: (yaw, pitch, zoom, offset), to: end, part: part, duration: duration)
    }

    mutating func advance(by delta: Double) {
        if var journey {
            journey.elapsed += delta
            let t = Ease.smooth(journey.elapsed / journey.duration)
            yaw = journey.from.yaw + (journey.to.yaw - journey.from.yaw) * t
            pitch = journey.from.pitch + (journey.to.pitch - journey.from.pitch) * t
            zoom = journey.from.zoom + (journey.to.zoom - journey.from.zoom) * t
            offset = journey.from.offset + (journey.to.offset - journey.from.offset) * t
            part = journey.part + (1 - journey.part) * t
            self.journey = journey.elapsed < journey.duration ? journey : nil
        } else if spin != .zero {
            rotate(by: spin * delta)
            spin *= exp(-3.2 * delta)
            if simd_length(spin) < 1 { spin = .zero }
        }
    }

    // MARK: - The camera

    var pose: CameraPose {
        CameraPose(yaw: yaw, pitch: pitch, distance: 1, target: stage.middle)
    }

    /// How far the studio is turned, in degrees.
    var light: Double {
        let stage = stage
        return stage.light + stage.lightBehind * (1 - cos(yaw * .pi / 180)) / 2
    }

    private func distance(aspect: Double) -> Double {
        let size = stage.size
        return max(size.y, size.x / aspect) / (2 * Framing.halfView * zoom)
    }

    /// Half the width and height of what can be seen at the middle of the watch, in metres.
    private func halfSize(aspect: Double) -> SIMD2<Double> {
        let height = distance(aspect: aspect) * Framing.halfView
        return [height * aspect, height]
    }

    func framing(aspect: Double) -> Framing {
        Framing(distance: distance(aspect: aspect), shift: offset / halfSize(aspect: aspect))
    }

    /// Which way the picture's right, up and back are for the watch.
    var directions: MovementRun.View {
        let turn = Framing.orientation(of: pose)
        return MovementRun.View(right: turn.act([1, 0, 0]), up: turn.act([0, 1, 0]), back: turn.act([0, 0, 1]))
    }

    /// Where in the view a place in the watch is, from -1 to 1 across and up, and how much of half its height a metre is there.
    func project(_ place: SIMD3<Double>, aspect: Double) -> (point: SIMD2<Double>, scale: Double) {
        let turn = Framing.orientation(of: pose)
        let eye = stage.middle + turn.act([offset.x, offset.y, distance(aspect: aspect)])
        let seen = turn.inverse.act(place - eye)
        let scale = 1 / (max(-seen.z, 1e-4) * Framing.halfView)
        return ([seen.x * scale / aspect, seen.y * scale], scale)
    }

    /// Where a point of the view falls on the plane of the bezel's face, x towards 3 o'clock and y towards 12.
    /// Nil from behind, or so far to the side that the case is in the way.
    func placeOnBezel(_ point: SIMD2<Double>, aspect: Double) -> SIMD2<Double>? {
        let turn = Framing.orientation(of: pose)
        let half = halfSize(aspect: aspect)
        let distance = distance(aspect: aspect)
        let eye = stage.middle + turn.act([offset.x, offset.y, distance])
        let ray = turn.act([point.x * half.x, point.y * half.y, -distance])
        guard ray.z < -0.25 * simd_length(ray) else { return nil }
        let place = eye + ray * ((Self.bezelHeight - eye.z) / ray.z)
        return [place.x, place.y]
    }

    /// How far the bezel's face is above the dial, in metres.
    private static let bezelHeight = 0.0005
}

/// The bezel as someone turns it: in clicks, 24 to a turn as on the real one.
struct BezelGrip {
    static let click = 2 * Double.pi / 24
    /// The ring that can be taken hold of, in metres from the middle of the dial.
    private static let ring = 0.0160...0.0212

    /// Clicks away from where the second time zone puts it, clockwise.
    private(set) var clicks = 0
    private var shown = 0.0
    private var grip: (angle: Double, travel: Double)?

    var isHeld: Bool { grip != nil }
    var isMoving: Bool { shown != Double(clicks) }
    /// Radians clockwise.
    var angle: Double { shown * Self.click }

    static func isOnRing(_ place: SIMD2<Double>) -> Bool { ring.contains(simd_length(place)) }

    mutating func take(at place: SIMD2<Double>) {
        grip = (atan2(place.x, place.y), Double(clicks) * Self.click)
    }

    /// - Returns: whether it clicked.
    mutating func drag(to place: SIMD2<Double>) -> Bool {
        guard var held = grip else { return false }
        let angle = atan2(place.x, place.y)
        held.travel += (angle - held.angle).remainder(dividingBy: 2 * .pi)
        held.angle = angle
        grip = held
        let now = Int((held.travel / Self.click).rounded())
        guard now != clicks else { return false }
        clicks = now
        return true
    }

    mutating func letGo() { grip = nil }

    mutating func turn(by clicks: Int) { self.clicks += clicks }

    mutating func reset() {
        grip = nil
        // The shorter way round.
        let place = (Double(clicks)).remainder(dividingBy: 24)
        shown += place - Double(clicks)
        clicks = 0
    }

    /// Each click snaps over.
    mutating func advance(by delta: Double) {
        shown += (Double(clicks) - shown) * (1 - exp(-28 * delta))
        if abs(Double(clicks) - shown) < 0.002 { shown = Double(clicks) }
    }
}

/// The crown as someone takes hold of it: across, it turns; along, it's pulled out or pushed in.
struct CrownGrip {
    private enum Kind { case pull, turn }
    private struct Grip {
        var point: SIMD2<Double>
        var start: SIMD2<Double>
        var kind: Kind?
        var pulled = 0
    }

    /// Where the crown is in the view, in points from its lower left corner, and which way it goes.
    struct Place {
        var middle: SIMD2<Double>
        var radius: Double
        /// Along the stem, outwards.
        var out: SIMD2<Double>
        /// Where the side that faces the camera goes as it turns clockwise, seen from outside. Nil straight from there.
        var turning: SIMD2<Double>?
        /// Whether the watch isn't in front of it.
        var isFacing: Bool

        /// - Parameters:
        ///   - spreading: how far the watch is apart, 1 being the usual.
        ///   - pulled: how far the crown is pulled out, in mm.
        init(in orbit: WatchOrbit, size: CGSize, spreading: Double, pulled: Double) {
            let view = orbit.directions
            let place = CrownGrip.middle + [pulled / 1_000, 0, -spreading * Layers.distance(of: "Crown") / 1_000]
            let seen = orbit.project(place, aspect: size.width / size.height)
            middle = (seen.point + 1) / 2 * [size.width, size.height]
            radius = CrownGrip.radius * seen.scale * size.height / 2
            out = [view.right.x, view.up.x]
            let flat = simd_length(SIMD2(view.back.y, view.back.z))
            turning = flat > 0.25 ? {
                let way = SIMD3(0, view.back.z / flat, -view.back.y / flat)
                return [simd_dot(way, view.right), simd_dot(way, view.up)]
            }() : nil
            isFacing = view.back.x > -0.35
        }

        func contains(_ point: SIMD2<Double>) -> Bool {
            isFacing && simd_distance(point, middle) < max(radius * 1.15, 10)
        }
    }

    /// The middle of the crown and half its width, in metres.
    private static let middle: SIMD3<Double> = [0.0222, 0, -0.0059]
    private static let radius = 0.003
    /// How far to pull for the next position, in points.
    private static let notch = 18.0
    private var grip: Grip?

    var isHeld: Bool { grip != nil }

    mutating func take(at point: SIMD2<Double>) { grip = Grip(point: point, start: point) }
    mutating func letGo() { grip = nil }

    /// - Returns: degrees to turn it by, clockwise as seen from outside, and positions to pull it out by.
    mutating func drag(to point: SIMD2<Double>, crown: Place) -> (turn: Double, pull: Int) {
        guard var held = grip else { return (0, 0) }
        defer { grip = held }
        let length = simd_length(crown.out)
        let along = simd_dot(point - held.start, crown.out)
        switch held.kind {
        case nil:
            let moved = simd_distance(point, held.start)
            guard moved >= 5 else { return (0, 0) }
            held.kind = length > 0.3 && abs(along) > moved * 0.75 * length ? .pull : .turn
            held.point = point
            return (0, 0)
        case .pull:
            let pulled = Int((along / length / Self.notch).rounded())
            defer { held.pulled = pulled }
            return (0, pulled - held.pulled)
        case .turn:
            defer { held.point = point }
            let turn: Double
            if let turning = crown.turning {
                turn = simd_dot(point - held.point, turning) / crown.radius
            } else {
                // Straight on, it goes round with the pointer.
                func angle(_ point: SIMD2<Double>) -> Double { atan2(point.x - crown.middle.x, point.y - crown.middle.y) }
                turn = (angle(point) - angle(held.point)).remainder(dividingBy: 2 * .pi)
            }
            return (turn * 180 / .pi, 0)
        }
    }
}
