import Foundation
import simd

/// Where someone has turned the watch to and how close they are, in its window.
struct WatchOrbit {
    /// A little to one side, so that it reads as a solid thing at first sight.
    private static let restingYaw = 24.0
    private static let restingPitch = 10.0
    /// The middle of the watch and its bracelet, in the watch's own space.
    private static let middle: SIMD3<Double> = [0, 0, -0.022]
    /// From here all of it fits, whichever way it is turned, in a window at least as wide as it is tall.
    private static let fittingDistance = 0.2
    private static let zoomRange = 0.8...2.9
    /// How far off the middle someone may look, in metres.
    private static let reach = 0.036

    private(set) var yaw = restingYaw
    private(set) var pitch = restingPitch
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
        zoom = Self.clamped(zoom * factor)
        offset = Self.clamped(offset + point * (before - halfSize(aspect: aspect)), zoom: zoom)
    }

    /// In steps, from the menu.
    mutating func step(by factor: Double, takesTime: Bool) {
        let zoom = Self.clamped((journey?.to.zoom ?? zoom) * factor)
        travel(to: (yaw, pitch, zoom, Self.clamped(offset, zoom: zoom)), over: takesTime ? 0.25 : 0)
    }

    mutating func reset(takesTime: Bool) {
        // The shorter way round.
        let turn = (Self.restingYaw - yaw).remainder(dividingBy: 360)
        travel(to: (yaw + turn, Self.restingPitch, 1, .zero), over: takesTime ? 0.7 : 0)
    }

    private static func clamped(_ zoom: Double) -> Double { min(max(zoom, zoomRange.lowerBound), zoomRange.upperBound) }

    /// There's nothing to look for off the middle until some of the watch is outside the window.
    private static func clamped(_ offset: SIMD2<Double>, zoom: Double) -> SIMD2<Double> {
        let limit = reach * max(0, 1 - 1 / zoom) * 1.4
        return simd_clamp(offset, [-limit, -limit], [limit, limit])
    }

    // MARK: - Time

    private mutating func travel(to end: (Double, Double, Double, SIMD2<Double>), over duration: Double) {
        spin = .zero
        guard duration > 0 else {
            (yaw, pitch, zoom, offset) = end
            journey = nil
            return
        }
        journey = Journey(from: (yaw, pitch, zoom, offset), to: end, duration: duration)
    }

    mutating func advance(by delta: Double) {
        if var journey {
            journey.elapsed += delta
            let t = Ease.smooth(journey.elapsed / journey.duration)
            yaw = journey.from.yaw + (journey.to.yaw - journey.from.yaw) * t
            pitch = journey.from.pitch + (journey.to.pitch - journey.from.pitch) * t
            zoom = journey.from.zoom + (journey.to.zoom - journey.from.zoom) * t
            offset = journey.from.offset + (journey.to.offset - journey.from.offset) * t
            self.journey = journey.elapsed < journey.duration ? journey : nil
        } else if spin != .zero {
            rotate(by: spin * delta)
            spin *= exp(-3.2 * delta)
            if simd_length(spin) < 1 { spin = .zero }
        }
    }

    // MARK: - The camera

    var pose: CameraPose {
        CameraPose(yaw: yaw, pitch: pitch, distance: 1, target: Self.middle)
    }

    private func distance(aspect: Double) -> Double { Self.fittingDistance * max(1, 1 / aspect) / zoom }

    /// Half the width and height of what can be seen at the middle of the watch, in metres.
    private func halfSize(aspect: Double) -> SIMD2<Double> {
        let height = distance(aspect: aspect) * Framing.halfView
        return [height * aspect, height]
    }

    func framing(aspect: Double) -> Framing {
        Framing(distance: distance(aspect: aspect), shift: offset / halfSize(aspect: aspect))
    }

    /// Where a point of the view falls on the plane of the bezel's face, x towards 3 o'clock and y towards 12.
    /// Nil from behind, or so far to the side that the case is in the way.
    func placeOnBezel(_ point: SIMD2<Double>, aspect: Double) -> SIMD2<Double>? {
        let turn = Framing.orientation(of: pose)
        let half = halfSize(aspect: aspect)
        let distance = distance(aspect: aspect)
        let eye = Self.middle + turn.act([offset.x, offset.y, distance])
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
