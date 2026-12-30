import Foundation
import simd

/// What movement.json says about how the movement turns. The parts and their file come together, from Sample Watch.
struct MovementMotion: Decodable, Sendable {
    /// Pairs in the file: what a value is for each x.
    struct Table: Decodable, Sendable {
        private let xs: [Double]
        private let values: [Double]

        init(from decoder: any Decoder) throws {
            let rows = try decoder.singleValueContainer().decode([[Double]].self)
            guard rows.count > 1, rows.allSatisfy({ $0.count == 2 }) else { throw CocoaError(.fileReadCorruptFile) }
            // Some run downwards.
            let sorted = rows[0][0] <= rows[rows.count - 1][0] ? rows : rows.reversed()
            xs = sorted.map { $0[0] }
            values = sorted.map { $0[1] }
        }

        var end: Double { xs[xs.count - 1] }

        /// Between two of the pairs too.
        func callAsFunction(_ x: Double) -> Double {
            guard x > xs[0] else { return values[0] }
            guard x < end else { return values[values.count - 1] }
            var low = 0, high = xs.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if xs[middle] <= x { low = middle } else { high = middle }
            }
            return values[low] + (values[high] - values[low]) * (x - xs[low]) / (xs[high] - xs[low])
        }
    }

    /// Written as "3/7".
    struct Ratio: Decodable, Sendable {
        let value: Double

        init(from decoder: any Decoder) throws {
            let parts = try decoder.singleValueContainer().decode(String.self).split(separator: "/").compactMap { Double($0) }
            guard (1...2).contains(parts.count), parts.last != 0 else { throw CocoaError(.fileReadCorruptFile) }
            value = parts.count == 2 ? parts[0] / parts[1] : parts[0]
        }
    }

    struct Balance: Decodable, Sendable { var hertz, swing, lift, pin, arm: Double }
    struct Lever: Decodable, Sendable { var rest: Double }
    struct Escape: Decodable, Sendable { var teeth: Double; var there, back: Table }
    struct Date: Decodable, Sendable { var pitch: Double; var push, jumper: Table }
    struct Winding: Decodable, Sendable {
        var turnsPerRotorTurn, turnsPerRatchetTurn: [String: Ratio]
        var pinionPerRatchetTurn: Ratio
        var click, pawl: Table
        var clickSpringPerClick: Double
    }
    struct Star: Decodable, Sendable { var start, free: Double; var table: Table }
    struct Setting: Decodable, Sendable {
        var step: Double
        var stem, yokeArm: SIMD2<Double>
        var laws: [String: Table]
        var slide, hop: Table
        var settingPerCrownTurn, correctorPerSettingTurn, minuteHandPerCrownTurn: Ratio
        var correctorTeeth, fit, rollIn: Double
        var star: Star
    }
    struct Spring: Decodable, Sendable {
        struct State: Decodable, Sendable { var at: Double; var r: [Double] }
        var turns, turnsPerUnit, way, outerAngle: Double
        var empty, full: Double?
        var states: [State]
    }
    struct Springs: Decodable, Sendable {
        var hairspring, mainspring: Spring

        private enum CodingKeys: String, CodingKey { case hairspring = "Hairspring", mainspring = "Mainspring" }
    }

    var axes: [String: SIMD2<Double>]
    var balance: Balance
    var lever: Lever
    var escape: Escape
    var turnsPerEscapeTurn, turnsPerMinuteHandTurn: [String: Ratio]
    var date: Date
    var winding: Winding
    var setting: Setting
    var springs: Springs

    init(json: Data) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        self = try decoder.decode(MovementMotion.self, from: json)
        // What the rest counts on.
        let turning = ["CentreWheel", "Barrel", "SecondHand"].allSatisfy { turnsPerEscapeTurn[$0] != nil }
            && ["MinuteHand", "HourHand", "GmtHand", "MinuteWheel", "DateDriver"].allSatisfy { turnsPerMinuteHandTurn[$0] != nil }
            && ["Reverser1Pinion", "Reverser2Pinion"].allSatisfy { winding.turnsPerRatchetTurn[$0] != nil }
            && ["Reverser1", "Reverser2"].allSatisfy { winding.turnsPerRotorTurn[$0] != nil }
        let isWhole = [springs.hairspring, springs.mainspring].allSatisfy { spring in
            spring.states.count > 1 && spring.states.allSatisfy { $0.r.count == spring.states[0].r.count && $0.r.count > 1 }
        }
        guard turning, isWhole, setting.laws["SettingRocker"] != nil, springs.mainspring.empty != nil, springs.mainspring.full != nil,
              ["Barrel", "SettingRocker"].allSatisfy({ axes[$0] != nil }) else { throw CocoaError(.fileReadCorruptFile) }
    }
}

/// Where the crown can be.
enum CrownPosition: Int, CaseIterable, Sendable {
    /// It winds.
    case pushedIn
    /// Half out: it sets the date.
    case date
    /// All the way out: it stops the watch and sets the hands.
    case time

    /// What the menu calls putting it there.
    var command: String {
        switch self {
        case .pushedIn: String(localized: "Push In to Wind")
        case .date: String(localized: "Pull Out to Set the Date")
        case .time: String(localized: "Pull Out to Set the Time")
        }
    }

    var help: String {
        switch self {
        case .pushedIn: String(localized: "Drag to wind the watch, or pull out to set the date and the time")
        case .date: String(localized: "Drag to set the date, or pull further out to set the time")
        case .time: String(localized: "Drag to set the time, and push in to start the watch")
        }
    }
}

/// Everything that moves, worked out from how far the watch has run and what has been done to it.
///
/// Angles in degrees, clockwise as seen from the front. Places in mm, as in the model's file: x towards 3 o'clock, y away from
/// the dial, z towards 12. Website/js/works.js is a translation of this.
struct Mechanism: Sendable {
    let motion: MovementMotion
    private let perEscape: [String: Double]
    private let perMinuteHand: [String: Double]
    private let perRotor: [String: Double]
    private let perRatchet: [String: Double]
    private let pinionPerRatchet: Double
    private let settingPerCrown: Double
    private let correctorPerSetting: Double
    private let minuteHandPerCrown: Double
    private static let reversers = ["Reverser1", "Reverser2"]

    init(_ motion: MovementMotion) {
        self.motion = motion
        perEscape = motion.turnsPerEscapeTurn.mapValues(\.value)
        perMinuteHand = motion.turnsPerMinuteHandTurn.mapValues(\.value)
        perRotor = motion.winding.turnsPerRotorTurn.mapValues(\.value)
        perRatchet = motion.winding.turnsPerRatchetTurn.mapValues(\.value)
        pinionPerRatchet = motion.winding.pinionPerRatchetTurn.value
        settingPerCrown = motion.setting.settingPerCrownTurn.value
        correctorPerSetting = motion.setting.correctorPerSettingTurn.value
        minuteHandPerCrown = motion.setting.minuteHandPerCrownTurn.value
    }

    struct State: Sendable {
        /// Seconds that the watch has run since some midnight.
        var run = 0.0
        /// How far the minute hand was set by.
        var hand = 0.0
        var rotor = 0.0
        /// The ratchet wheel's turn, anticlockwise.
        var wound = 0.0
        /// Turns that the mainspring has slipped.
        var eased = 0.0
        var crown = 0.0
        /// The setting wheel's turn.
        var setting = 0.0
        /// The crown's position, and anything between two.
        var pull = 0.0
        /// How often the crown has set the date on.
        var dates = 0.0
        /// How many steps the date's finger had made when the crown was last pulled out for it.
        var star = 0.0
    }

    struct Pose: Sendable {
        var turns: [String: Double] = [:]
        var corrector = 0.0
        /// Of the sliding pinion, in mm.
        var slide = 0.0
        var pinion = 0.0
        var pawls: [Double] = []
        var crown = 0.0
        /// How far the crown is out, in mm.
        var out = 0.0
        /// How far the springs are bent: the balance's turn, and turns of winding.
        var hairspring = 0.0
        var mainspring = 0.0
    }

    /// What moves a part: turns, and a slide, one after the other.
    enum Step: Sendable {
        /// About an axis from front to back, at x and z.
        case turn(SIMD2<Double>, Double)
        /// About the stem, at y and z.
        case roll(SIMD2<Double>, Double)
        /// Towards 3 o'clock, in mm.
        case slide(Double)
    }

    // MARK: - Where everything is

    /// The balance's own angle, the lever's, and how far the escape wheel has turned.
    private func escapement(_ run: Double) -> (angle: Double, lean: Double, wheel: Double) {
        let balance = motion.balance
        let turns = run * balance.hertz
        let swings = (turns + 1e-12).rounded(.down)
        let angle = balance.swing * cos(2 * .pi * (turns - swings))
        let pin = angle * .pi / 180
        let lean = abs(angle) < balance.lift
            ? atan2(balance.pin * sin(pin), balance.arm - balance.pin * cos(pin)) * 180 / .pi
            : (angle < 0 ? -1 : 1) * motion.lever.rest
        let table = turns - swings < 0.5 ? motion.escape.there : motion.escape.back
        return (angle, lean, swings * 360 / motion.escape.teeth + table(lean))
    }

    /// How far a reverser's wheel has slipped by its pawls, clockwise from the pinion below it.
    private func slip(_ state: State, _ reverser: String) -> Double {
        perRotor[reverser]! * state.rotor - perRatchet[reverser + "Pinion"]! * state.wound
    }

    private func rocker(_ pull: Double) -> Double { motion.setting.laws["SettingRocker"]!(pull) }

    /// How far the finger that sets the date is past its start.
    private func finger(_ state: State) -> Double {
        rocker(1) - correctorPerSetting * (state.setting - rocker(1)) - motion.setting.star.start
    }

    /// Turns of winding in the mainspring, from the middle between empty and full.
    func power(_ state: State) -> Double {
        (state.wound + perEscape["Barrel"]! * escapement(state.run).wheel) / 360 - state.eased
    }

    /// - Parameter dateOf: the day of the month so many days after the midnight that `run` counts from.
    func pose(_ state: State, dateOf: (Int) -> Int = { 1 + $0 }) -> Pose {
        var pose = Pose()
        pose.turns.reserveCapacity(48)
        let (angle, lean, wheel) = escapement(state.run)
        pose.turns["Balance"] = motion.balance.swing - angle
        pose.turns["Lever"] = lean - motion.lever.rest
        for (name, ratio) in perEscape { pose.turns[name] = ratio * wheel }
        let minute = perEscape["CentreWheel"]! * wheel + state.hand
        for (name, ratio) in perMinuteHand { pose.turns[name] = ratio * minute }
        for (name, law) in motion.setting.laws { pose.turns[name] = law(state.pull) }
        for (name, ratio) in perRotor { pose.turns[name] = ratio * state.rotor }
        for (name, ratio) in perRatchet { pose.turns[name] = ratio * state.wound }
        pose.turns["Rotor"] = state.rotor
        let click = motion.winding.click(state.wound.modulo(motion.winding.click.end))
        pose.turns["Click"] = click
        pose.turns["ClickSpring"] = motion.winding.clickSpringPerClick * click

        // The date: its driver turns once a day, and pushes for the last two hours of it.
        let driven = perMinuteHand["DateDriver"]! * minute / 360
        let days = (driven + 1e-9).rounded(.down)
        let part = (driven - days) * 360
        // How far the ring has been pushed on from where it rests, and how much of that the jumper still feels.
        var push = part > 180 ? motion.date.push(part - 360) : 0
        var creep = push

        pose.turns["SettingWheel"] = state.setting
        pose.corrector = -correctorPerSetting * (state.setting - rocker(state.pull))
        if abs(state.pull - 1) < 1e-6 {
            let finger = finger(state)
            let pushed = motion.setting.star.table(finger.modulo(90))
            push += ((finger / 90).rounded(.down) - state.star) * motion.date.pitch + pushed
            creep = pushed < motion.date.pitch * 0.9 ? pushed : 0
        }
        pose.turns["DateWheel"] = (Double(dateOf(Int(days)) - 1) + state.dates) * motion.date.pitch + push
        pose.turns["DateJumper"] = -motion.date.jumper(creep)

        // The stem's line: the winding pinion is geared to the crown wheel, the sliding pinion sits on the stem's square.
        pose.pinion = pinionPerRatchet * state.wound
        let hop = state.pull < 0.05 ? motion.setting.hop((pose.pinion - state.crown).modulo(motion.setting.hop.end)) : 0
        pose.slide = motion.setting.slide(state.pull) - hop
        let yoke = motion.setting.yokeArm
        pose.turns["Yoke"] = (atan2(yoke.x + pose.slide, yoke.y) - atan2(yoke.x, yoke.y)) * 180 / .pi
        pose.pawls = Self.reversers.map { motion.winding.pawl(slip(state, $0).modulo(motion.winding.pawl.end)) }
        pose.crown = state.crown
        pose.out = motion.setting.step * state.pull
        pose.hairspring = motion.balance.swing - angle
        pose.mainspring = power(state)
        return pose
    }

    func steps(_ name: String, in pose: Pose) -> [Step] {
        func about(_ part: String, _ angle: Double?) -> Step { .turn(motion.axes[part] ?? .zero, angle ?? 0) }
        switch name {
        case "CorrectorWheel": return [about(name, pose.corrector), about("SettingRocker", pose.turns["SettingRocker"])]
        case "WindingPinion": return [.roll(motion.setting.stem, pose.pinion)]
        case "SlidingPinion": return [.roll(motion.setting.stem, pose.crown), .slide(pose.slide)]
        case "Stem", "Crown": return [.roll(motion.setting.stem, pose.crown), .slide(pose.out)]
        // It turns with the barrel. Its points do the rest, as those of the hairspring do.
        case "Mainspring": return [about("Barrel", pose.turns["Barrel"])]
        default:
            // A pawl goes round with the pinion that carries it.
            for (reverser, angle) in zip(Self.reversers, pose.pawls) where name.hasPrefix(reverser + "Pawl") {
                return [about(name, angle), about(reverser + "Pinion", pose.turns[reverser + "Pinion"])]
            }
            guard motion.axes[name] != nil, let angle = pose.turns[name] else { return [] }
            return [about(name, angle)]
        }
    }

    // MARK: - What turning things does

    /// Turns the rotor, either way. A pawl holds only once it has reached the next tooth, so a little is lost at each change
    /// of way.
    /// - Returns: how many teeth the pawls have clicked over.
    func turnRotor(_ state: inout State, by turn: Double) -> Int {
        let tooth = motion.winding.pawl.end
        func teeth(_ reverser: String) -> Double { (slip(state, reverser) / tooth + 1e-6).rounded(.down) }
        var left = turn, clicks = 0.0
        while abs(left) > 1e-12 {
            let step = min(max(left, -5), 5)
            left -= step
            let held = Self.reversers.map(teeth)
            state.rotor += step
            for (reverser, held) in zip(Self.reversers, held) {
                let short = held * tooth - slip(state, reverser)
                if short > 0 { state.wound += short / -perRatchet[reverser + "Pinion"]! }
                clicks += max(0, teeth(reverser) - held)
            }
        }
        return Int(clicks.rounded())
    }

    /// How far the winding pinion is ahead of the stem, in teeth of theirs. They slip one way and hold the other.
    func slack(_ state: State) -> Double { (pinionPerRatchet * state.wound - state.crown) / motion.setting.hop.end }

    /// Turns the crown, clockwise as seen from outside, from 3 o'clock. What it does depends on how far it is pulled out.
    func turnCrown(_ state: inout State, by turn: Double) {
        if state.pull < 0.05 {
            let held = (slack(state) + 1e-6).rounded(.down)
            state.crown += turn
            state.wound += max(0, held - slack(state)) * motion.setting.hop.end / pinionPerRatchet
            return
        }
        // The finger only pushes the date on, so there the crown only turns one way.
        if abs(state.pull - 1) < 1e-6, turn * settingPerCrown * correctorPerSetting > 0 { return }
        state.crown += turn
        state.setting += settingPerCrown * turn
        if state.pull > 1.95 { state.hand += minuteHandPerCrown * turn }
    }

    /// The state with the crown at another position. Teeth that come together must find each other's gaps, so the crown is
    /// turned by what that takes, as one does by feel.
    func moved(_ from: State, to position: CrownPosition) -> State {
        var state = from
        let star = motion.setting.star, perSetting = -correctorPerSetting
        if abs(state.pull - 1) < 1e-6, position != .date {
            // Leaving the date: the finger finishes its step first.
            let finger = finger(state), part = finger.modulo(90)
            state.dates += (finger / 90).rounded(.down) - state.star + (star.table(part) > motion.date.pitch * 0.9 ? 1 : 0)
            let more = part > star.free ? (90 * (finger / 90 - 1e-9).rounded(.up) + star.free - finger) / perSetting : 0
            state.setting += more
            state.crown += more / settingPerCrown
        }
        var turn = 0.0
        switch position {
        case .pushedIn: break
        case .date:
            let finger = finger(state)
            let wanted = (star.free - finger + 45).modulo(90) - 45
            turn = wanted / perSetting
            state.star = ((finger + wanted - star.free) / 90).rounded()
        case .time:
            let minuteWheel = perMinuteHand["MinuteWheel"]! * (perEscape["CentreWheel"]! * escapement(state.run).wheel + state.hand)
            let corrector = rocker(2) - correctorPerSetting * (state.setting - rocker(2))
            let gap = 360 / motion.setting.correctorTeeth
            let away = motion.setting.fit - minuteWheel * 36 / motion.setting.correctorTeeth - corrector
            turn = ((away + gap / 2).modulo(gap) - gap / 2) / perSetting
        }
        state.setting += turn
        state.crown += turn / settingPerCrown
        state.pull = Double(position.rawValue)
        return state
    }

    /// On the way to `end`, with the crown at `pull`. The corrector wheel swings in without turning, so the crown follows a
    /// little.
    func between(_ end: State, pull: Double) -> State {
        var turn = (rocker(pull) - rocker(end.pull)) * (1 + 1 / correctorPerSetting)
        if end.pull == 2 { turn -= motion.setting.rollIn * (rocker(max(pull, 1.6)) - rocker(2)) / correctorPerSetting }
        var state = end
        state.setting += turn
        state.crown += turn / settingPerCrown
        state.pull = pull
        return state
    }
}

extension Double {
    /// What is left after going down in whole steps of `size`: from 0 up to it.
    func modulo(_ size: Double) -> Double { self - size * (self / size).rounded(.down) }
}

/// A flat spiral spring, which bends as it's wound: every point keeps its place along it while the radii change.
struct SpiralSpring {
    private let spring: MovementMotion.Spring
    private let axis: SIMD2<Double>
    /// How far along the spring each point is, how far beside its middle line, and its normal, outwards and along.
    private let points: [(along: Double, beside: Double, normal: SIMD2<Double>)]
    private var shown = Double.nan

    /// - Parameters:
    ///   - positions: in mm, in the model's file's space.
    init(_ spring: MovementMotion.Spring, axis: SIMD2<Double>, positions: [SIMD3<Float>], normals: [SIMD3<Float>]) {
        self.spring = spring
        self.axis = axis
        let rest = Self.radii(of: spring, at: 0)
        let sweep = spring.way * 360 * spring.turns
        points = zip(positions, normals).map { position, normal in
            let place = SIMD2(Double(position.x), Double(position.z)) - axis
            let radius = max(simd_length(place), 1e-9), outward = place / radius
            let angle = atan2(place.y, place.x) * 180 / .pi - spring.outerAngle + sweep
            let turns = ((Self.place(of: radius, in: rest) * sweep - angle) / 360).rounded()
            let along = min(max((angle + 360 * turns) / sweep, -0.01), 1.01)
            let flat = SIMD2(Double(normal.x), Double(normal.z))
            return (along, radius - Self.radius(at: along, of: rest),
                    [simd_dot(flat, outward), flat.y * outward.x - flat.x * outward.y])
        }
    }

    /// - Parameters:
    ///   - amount: the balance's turn for the hairspring, turns of winding for the mainspring.
    ///   - place: takes each point's x and z, in mm, and those of its normal.
    /// - Returns: false if it would look the same as last time.
    mutating func bend(to amount: Double, place: (Int, SIMD2<Double>, SIMD2<Double>) -> Void) -> Bool {
        // A thousandth of a mm at the outer end.
        if abs(amount - shown) * 360 * abs(spring.turnsPerUnit) < 0.02 { return false }
        shown = amount
        let radii = Self.radii(of: spring, at: amount)
        let sweep = spring.way * 360 * (spring.turns + amount * spring.turnsPerUnit)
        for (index, point) in points.enumerated() {
            let angle = (spring.outerAngle - sweep * (1 - point.along)) * .pi / 180
            let outward = SIMD2(cos(angle), sin(angle)), onward = SIMD2(-outward.y, outward.x)
            let radius = Self.radius(at: point.along, of: radii) + point.beside
            place(index, axis + radius * outward, point.normal.x * outward + point.normal.y * onward)
        }
        return true
    }

    private static func radii(of spring: MovementMotion.Spring, at amount: Double) -> [Double] {
        let states = spring.states
        var i = 0
        while i < states.count - 2, states[i + 1].at < amount { i += 1 }
        let part = (amount - states[i].at) / (states[i + 1].at - states[i].at)
        return zip(states[i].r, states[i + 1].r).map { $0 + ($1 - $0) * part }
    }

    private static func radius(at along: Double, of radii: [Double]) -> Double {
        let place = min(max(along, 0), 1) * Double(radii.count - 1), i = min(Int(place), radii.count - 2)
        return radii[i] + (radii[i + 1] - radii[i]) * (place - Double(i))
    }

    private static func place(of radius: Double, in radii: [Double]) -> Double {
        guard radius > radii[0] else { return 0 }
        guard let next = radii.firstIndex(where: { $0 >= radius }), next > 0 else { return 1 }
        let part = (radius - radii[next - 1]) / (radii[next] - radii[next - 1])
        return (Double(next - 1) + part) / Double(radii.count - 1)
    }
}
