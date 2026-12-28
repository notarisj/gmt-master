import Foundation
import simd

/// Where the camera is, orbiting a point on the watch. Angles in degrees, lengths in metres.
struct CameraPose {
    /// Positive looks at the watch from the crown side.
    var yaw: Double
    /// Positive looks down on it from the 12 o'clock side.
    var pitch: Double
    var roll: Double = 0
    var distance: Double
    /// The point looked at, in the watch's own space: x towards 3 o'clock, y towards 12, z out of the dial.
    var target: SIMD3<Double> = .zero

    static func mix(_ a: CameraPose, _ b: CameraPose, _ t: Double) -> CameraPose {
        CameraPose(
            yaw: a.yaw + (b.yaw - a.yaw) * t,
            pitch: a.pitch + (b.pitch - a.pitch) * t,
            roll: a.roll + (b.roll - a.roll) * t,
            distance: a.distance + (b.distance - a.distance) * t,
            target: a.target + (b.target - a.target) * t
        )
    }
}

/// One camera move. The watch takes one side of the screen and the clock the other.
struct Shot {
    enum Side { case left, right }

    var side: Side
    var start: CameraPose
    var end: CameraPose
    /// Degrees the camera swings through as the lights come up, before it settles into its slow drift.
    var arrival: Double
    /// Turns the bezel, click by click, back to where it rests.
    var turnsBezel = false
}

/// Everything one frame needs. Worked out from the elapsed time alone, so any frame can be drawn on its own.
struct Frame {
    /// Its place in the running order.
    var shotIndex: Int
    var side: Shot.Side
    var camera: CameraPose
    /// 0 dark, 1 fully lit.
    var light: Double
    /// Degrees the studio lights are turned around the watch.
    var lightAngle: Double
    /// 0 off, 1 the luminous markers at their brightest.
    var lume: Double
    /// How far the digital clock has faded in, 0 to 1.
    var clock: Double
    /// Radians the bezel is away from where it rests.
    var bezel: Double
    /// 1 with the hands at the display position, 0 once they show the time.
    var setting: Double
}

/// The running order: each shot opens in the dark on the glowing markers, the studio lights sweep up,
/// the camera drifts, then the lights go down and the glow fades out.
struct Choreography {
    /// Seconds each shot lasts. The openings, the endings and the bezel take as long as ever; the drift fills the rest.
    var shotDuration = Double(SaverSettings.standardShotDuration)
    /// Seconds at the end of a shot when the lights are down and only the glow is left, fading.
    static let ending = 1.9

    /// Fewer, gentler moves for people who turned on Reduce Motion: fades only.
    var reduceMotion = false

    static let shots: [Shot] = [
        // Three-quarter portrait.
        Shot(side: .left,
             start: CameraPose(yaw: 36, pitch: 9, distance: 0.188, target: [0, 0, -0.012]),
             end: CameraPose(yaw: 22, pitch: 5, distance: 0.176, target: [0, 0, -0.010]),
             arrival: 24),
        // Dial close-up, low across the hands.
        Shot(side: .right,
             start: CameraPose(yaw: -34, pitch: -20, roll: -5, distance: 0.098, target: [0.001, 0.001, 0]),
             end: CameraPose(yaw: -20, pitch: -11, roll: -2, distance: 0.092, target: [0.001, 0.002, 0]),
             arrival: -18),
        // Face on, with the bezel clicking home.
        Shot(side: .left,
             start: CameraPose(yaw: 9, pitch: 7, distance: 0.150, target: [0, 0, -0.004]),
             end: CameraPose(yaw: -4, pitch: 2, distance: 0.142, target: [0, 0, -0.004]),
             arrival: 14, turnsBezel: true),
        // Past the crown.
        Shot(side: .right,
             start: CameraPose(yaw: 58, pitch: 12, roll: 3, distance: 0.150, target: [0.006, 0, -0.008]),
             end: CameraPose(yaw: 44, pitch: 8, roll: 1, distance: 0.142, target: [0.004, 0, -0.006]),
             arrival: 22),
        // From above, down the bracelet.
        Shot(side: .left,
             start: CameraPose(yaw: -30, pitch: 34, roll: 6, distance: 0.180, target: [0, 0.002, -0.010]),
             end: CameraPose(yaw: -18, pitch: 24, roll: 3, distance: 0.168, target: [0, 0.001, -0.008]),
             arrival: -24),
        // Date and crown guards, close.
        Shot(side: .right,
             start: CameraPose(yaw: 26, pitch: 18, roll: 4, distance: 0.088, target: [0.005, 0, 0]),
             end: CameraPose(yaw: 16, pitch: 10, roll: 1, distance: 0.082, target: [0.005, 0.001, 0]),
             arrival: 16),
    ]

    /// - Parameter shotOffset: how many shots to be ahead in the running order.
    func frame(at elapsed: Double, shotOffset: Int = 0) -> Frame {
        let time = max(elapsed, 0)
        let count = Int(time / shotDuration)
        let index = (count + shotOffset) % Self.shots.count
        let shot = Self.shots[index]
        let t = time - Double(count) * shotDuration
        let end = shotDuration

        let lightsUp = Ease.smooth(t, from: 0.9, to: 4.4)
        let lightsDown = Ease.smooth(t, from: end - 4.2, to: end - Self.ending)
        let light = lightsUp * (1 - lightsDown)

        // The glow shows whenever the lights are down, except at the very ends of the shot, which are black.
        let glowIn = Ease.smooth(t, from: 0, to: 1.0)
        let glowOut = 1 - Ease.smooth(t, from: end - 1.5, to: end - 0.1)
        let lume = glowIn * glowOut * pow(1 - light, 2)

        let clock = Ease.smooth(t, from: 2.4, to: 4.2) * (1 - Ease.smooth(t, from: end - 3.6, to: end - 2.0))

        let pose = pose(of: shot, at: t)
        var lightAngle = 0.0
        var bezel = 0.0
        if !reduceMotion {
            lightAngle = -75 * (1 - Self.settle(t / 8)) + 26 * (t / end - 0.5)
            if shot.turnsBezel { bezel = Self.bezelAngle(at: t) }
        }

        // Only the very first shot sets the hands; after that they simply keep time.
        let setting = reduceMotion || count > 0 ? 0 : 1 - Ease.smooth(t, from: 2.0, to: 7.0)

        return Frame(shotIndex: index, side: shot.side, camera: pose, light: light, lightAngle: lightAngle,
                     lume: lume, clock: clock, bezel: bezel, setting: setting)
    }

    private func pose(of shot: Shot, at t: Double) -> CameraPose {
        guard !reduceMotion else { return .mix(shot.start, shot.end, 0.5) }
        var pose = CameraPose.mix(shot.start, shot.end, t / shotDuration)
        let arriving = 1 - Self.settle(t / 6.5)
        pose.yaw += shot.arrival * arriving
        pose.distance *= 1 + 0.10 * arriving
        return pose
    }

    /// One place for the camera to stand through each shot, in running order.
    func framings(for layout: ScreenLayout, of watch: WatchModel) -> [Framing] {
        // From the clock's first appearance to its last.
        let moments = [2.4, 3.2, 4.5, 7, shotDuration / 3, shotDuration * 5 / 9, shotDuration * 7 / 9, shotDuration - 2]
        return Self.shots.map { shot in
            Framing(poses: moments.map { pose(of: shot, at: $0) }, side: shot.side, layout: layout,
                    outline: .of(watch))
        }
    }

    /// Fast at first, then a long glide to a stop: how a weighted camera head comes to rest.
    private static func settle(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return 1 - pow(1 - t, 4)
    }

    /// Twelve of the bezel's 24 clicks, one hour each, slowing down as it gets there.
    private static func bezelAngle(at t: Double) -> Double {
        let clicks = 12.0
        let progress = Ease.smooth(t, from: 7, to: 15) * clicks
        let whole = progress.rounded(.down)
        // Each click holds, then snaps over.
        let snapped = whole + Ease.smooth(progress - whole, from: 0.45, to: 1)
        return -(clicks - snapped) / 24 * 2 * .pi
    }
}
