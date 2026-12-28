import Foundation
import simd

/// How the watch and the clock share the screen: side by side, or one above the other where it is taller than wide.
/// On its own, either takes the middle.
struct ScreenLayout: Equatable {
    /// The display's width divided by its height.
    var aspect: Double
    var content = Content.watchAndClock

    var isStacked: Bool { aspect < 1 }

    /// The middle of the clock, as fractions of the width and height from the top left.
    func clockCentre(side: Shot.Side) -> CGPoint {
        if content == .clock { return CGPoint(x: 0.5, y: 0.5) }
        // Stacked, "left" is the watch on top.
        return isStacked ? CGPoint(x: 0.5, y: side == .left ? 0.80 : 0.20) : CGPoint(x: side == .left ? 0.76 : 0.24, y: 0.5)
    }

    /// The most of the width the clock may take.
    var clockWidth: Double { isStacked || content == .clock ? 0.88 : 0.36 }

    /// The length the clock's sizes are fractions of.
    func clockUnit(in size: CGSize) -> CGFloat {
        let unit = isStacked ? min(size.width, size.height / 1.6) : min(size.height, size.width / 1.6)
        return content == .clock && !isStacked ? unit * 1.5 : unit
    }

    /// How far from the middle of the screen towards the clock the watch may reach, where 1 is the edge.
    fileprivate var reachTowardsClock: Double { content == .watch ? .infinity : isStacked ? 0.28 : 0.14 }
    /// Where the watch sits when nothing stops it.
    fileprivate var restingPlace: Double { content == .watch ? 0 : isStacked ? 0.34 : 0.40 }
}

/// Where the camera stands for a whole shot, so that the watch never runs under the clock.
struct Framing {
    /// Multiplies the shot's own distance; 1 unless the watch wouldn't fit.
    var distance = 1.0
    /// How far the camera is moved right and up, as fractions of half the picture's width and height.
    var shift = SIMD2<Double>.zero

    /// Half the lens's vertical angle.
    static let halfView = tan(24.0 / 2 * .pi / 180)

    static func orientation(of pose: CameraPose) -> simd_quatd {
        func rotation(_ degrees: Double, _ axis: SIMD3<Double>) -> simd_quatd {
            simd_quatd(angle: degrees * .pi / 180, axis: axis)
        }
        return rotation(pose.yaw, [0, 1, 0]) * rotation(-pose.pitch, [1, 0, 0]) * rotation(pose.roll, [0, 0, 1])
    }

    init(distance: Double, shift: SIMD2<Double>) {
        self.distance = distance
        self.shift = shift
    }

    /// - Parameter poses: the camera at moments through the time the clock shows.
    init(poses: [CameraPose], side: Shot.Side, layout: ScreenLayout, outline: WatchOutline) {
        // Which way the watch lies from the middle: left or right, up or down.
        let outward = layout.isStacked ? (side == .left ? 1.0 : -1) : (side == .left ? -1.0 : 1)
        while distance < 5 {
            var across = Allowed(), along = Allowed()
            for pose in poses {
                let turn = Self.orientation(of: pose).inverse
                let far = pose.distance * distance
                for part in outline.points {
                    let point = turn.act(part.position - pose.target)
                    // Half the picture's height at this point's depth, against the target's.
                    let depth = (far - point.z) / far
                    let x = point.x / (far * Self.halfView * layout.aspect)
                    let y = point.y / (far * Self.halfView)
                    // Everything stays clear of the clock. The bracelet may run off the outer edge; the dial may not.
                    let main = layout.isStacked ? y : x
                    along.keep(main * outward, depth: depth, above: -layout.reachTowardsClock)
                    if part.isDial {
                        along.keep(main * outward, depth: depth, below: 0.98)
                        if layout.content == .watch { along.keep(main * outward, depth: depth, above: -0.98) }
                    }
                    if layout.isStacked {
                        across.keep(x, depth: depth, above: -0.95)
                        across.keep(x, depth: depth, below: 0.95)
                    }
                }
            }
            if let along = along.nearest(to: -layout.restingPlace), let across = across.nearest(to: 0) {
                shift = layout.isStacked ? [across, along * outward] : [along * outward, across]
                return
            }
            distance *= 1.02
        }
    }

    /// The camera shifts that keep every point within its limits.
    private struct Allowed {
        var lower = -Double.infinity
        var upper = Double.infinity

        mutating func keep(_ point: Double, depth: Double, above limit: Double) { upper = min(upper, point - limit * depth) }
        mutating func keep(_ point: Double, depth: Double, below limit: Double) { lower = max(lower, point - limit * depth) }

        func nearest(to wish: Double) -> Double? { lower <= upper ? min(max(wish, lower), upper) : nil }
    }
}
