import Foundation
import simd

/// The movement of the watch on show. It runs by the exact time; what someone does with the crown comes on top of that.
struct MovementRun {
    /// What could be heard.
    struct Heard {
        /// Clicks of the rotor's pawls.
        var pawls = 0
        /// Clicks of the ratchet wheel and of the crown's slanted teeth.
        var winds = 0
        /// Whether the crown came to another position.
        var hasPulled = false
        var hasDateJumped = false
    }

    /// Which way the picture's right, up and back are for the watch.
    struct View {
        var right, up, back: SIMD3<Double>
    }

    let mechanism: Mechanism
    private(set) var state = Mechanism.State()
    /// How the parts stand now.
    private(set) var pose = Mechanism.Pose()

    /// The home clock's midnight that `state.run` counts from, as that clock shows it and as a moment, and how far the clock
    /// was ahead of GMT then. In seconds.
    private var start: (midnight: Double, moment: Double, ahead: Double)?
    private var zoneHand = 0.0
    /// Seconds that the watch is behind, for as long as it was stopped.
    private var behind = 0.0
    private var pull: Pull?
    private var reset: Reset?

    private var rotorSpeed = 0.0
    private var isWinding = false
    /// Where the watch was in the last frame, and how fast it went, in the room.
    private var place: SIMD3<Double>?
    private var speed = SIMD3<Double>.zero
    private var before: (wound: Double, slack: Double, pull: Double, date: Double)?

    private struct Pull {
        var start: Double
        var position: CrownPosition
        var end: Mechanism.State
        var elapsed = 0.0
        /// How far off the crown and the setting wheel were at first.
        var crown, setting: Double
    }

    private struct Reset {
        var duration: Double
        var elapsed = 0.0
        var behind, hand, dates: Double
    }

    private static let gravity = 9.81
    /// How strongly the rotor is pulled round for each m/s², in 1/s² a radian: its middle is 6.7 mm from its axis, and it turns
    /// as if all of it were 8.5 mm away.
    private static let rotorPull = 0.0067 / (0.0085 * 0.0085)
    /// How far the watch is from what it's turned about, in metres, by someone who holds it in their fingers.
    private static let arm = 0.02
    /// The hardest push that it gets from them, in m/s².
    private static let hardestPush = 3.0

    init(_ mechanism: Mechanism) { self.mechanism = mechanism }

    /// Where the crown is, or is going.
    var crown: CrownPosition { pull?.position ?? CrownPosition(rawValue: Int(state.pull.rounded())) ?? .pushedIn }

    private var limits: (empty: Double, full: Double) {
        let spring = mechanism.motion.springs.mainspring
        return (spring.empty ?? 0, spring.full ?? 0)
    }

    /// How far the mainspring is wound, 0 to 1.
    var power: Double { (mechanism.power(state) - limits.empty) / (limits.full - limits.empty) }

    /// Turns the wheels' own hands and date take the place of, in `reading`.
    func reading(over reading: DialReading) -> DialReading {
        func angle(_ name: String) -> Double { (pose.turns[name] ?? 0).modulo(360) * .pi / 180 }
        var reading = reading
        reading.hour = angle("HourHand")
        reading.minute = angle("MinuteHand")
        reading.second = angle("SecondHand")
        reading.gmt = angle("GmtHand")
        reading.date = angle("DateWheel")
        return reading
    }

    /// Seconds until the next beat, at which the balance lets a tooth past. Nil while it's stopped.
    var nextBeat: Double? {
        guard crown != .time, reset == nil else { return nil }
        let beat = 1 / (2 * mechanism.motion.balance.hertz)
        return beat - (state.run - beat / 2).modulo(beat)
    }

    // MARK: - Every frame

    /// Moves everything on.
    /// - Parameters:
    ///   - view: for which way is down.
    mutating func advance(by delta: Double, to date: Date, home: TimeZone, view: View) -> Heard {
        let ahead = Double(home.secondsFromGMT(for: date)), moment = date.timeIntervalSinceReferenceDate
        let start = self.start ?? {
            let midnight = ((moment + ahead) / 86_400).rounded(.down) * 86_400
            let start = (midnight: midnight, moment: midnight - ahead, ahead: ahead)
            self.start = start
            state.run = moment - start.moment
            // Half wound.
            state.eased = mechanism.power(state)
            return start
        }()
        let exact = moment - start.moment
        // The lever holds the balance while the hands are set.
        if crown == .time { behind = exact - state.run } else { state.run = exact - behind }
        // Another time zone, or summer time: only the hands and what turns with them go there.
        let zoneHand = (ahead - start.ahead) / 10
        state.hand += zoneHand - self.zoneHand
        self.zoneHand = zoneHand

        goBack(by: delta)
        movePull(by: delta)
        var heard = Heard()
        heard.pawls = swing(by: delta, view: view)
        keepWound()
        pose = mechanism.pose(state) { days in
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            return calendar.component(.day, from: Date(timeIntervalSinceReferenceDate: start.midnight + Double(days) * 86_400))
        }

        let now = (wound: state.wound, slack: mechanism.slack(state), pull: state.pull, date: dateAtRest)
        defer { before = now }
        guard let before else { return Heard() }
        func teeth(_ from: Double, _ to: Double) -> Int { Int(abs((to + 1e-6).rounded(.down) - (from + 1e-6).rounded(.down))) }
        let tooth = mechanism.motion.winding.click.end
        heard.winds = teeth(before.wound / tooth, now.wound / tooth)
        if before.pull < 0.05, now.pull < 0.05 { heard.winds += teeth(before.slack, now.slack) }
        heard.hasPulled = before.pull.rounded() != now.pull.rounded()
        heard.hasDateJumped = reset == nil && before.date != now.date
        return heard
    }

    /// Counts the days that the ring has come to rest at.
    private var dateAtRest: Double { ((pose.turns["DateWheel"] ?? 0) / mechanism.motion.date.pitch + 0.02).rounded(.down) }

    /// Call when it's shown again after a while: nothing that happened meanwhile is heard or felt.
    mutating func resume() {
        before = nil
        place = nil
        speed = .zero
        rotorSpeed = 0
    }

    // MARK: - The crown

    /// Clockwise as seen from outside.
    mutating func turnCrown(by degrees: Double) {
        if pull == nil, reset == nil { mechanism.turnCrown(&state, by: degrees) }
    }

    mutating func pullCrown(to position: CrownPosition) {
        guard reset == nil, position != crown else { return }
        var from = state
        if let pull {
            // Still on its way: from there it goes on.
            from = pull.end
            (from.run, from.hand, from.rotor, from.wound, from.eased) = (state.run, state.hand, state.rotor, state.wound, state.eased)
        }
        let end = mechanism.moved(from, to: position)
        let first = mechanism.between(end, pull: state.pull)
        pull = Pull(start: state.pull, position: position, end: end, crown: state.crown - first.crown,
                    setting: state.setting - first.setting)
    }

    private mutating func movePull(by delta: Double) {
        guard var pull else { return }
        pull.elapsed += delta
        let part = Ease.smooth(pull.elapsed / 0.22)
        var now = part < 1 ? mechanism.between(pull.end, pull: pull.start + (pull.end.pull - pull.start) * part) : pull.end
        now.crown += pull.crown * (1 - part)
        now.setting += pull.setting * (1 - part)
        // What went on meanwhile.
        (now.run, now.hand, now.rotor, now.wound, now.eased) = (state.run, state.hand, state.rotor, state.wound, state.eased)
        state = now
        self.pull = part < 1 ? pull : nil
    }

    // MARK: - Back to the exact time

    /// Whether the crown has made it show anything else.
    var isOff: Bool { crown != .pushedIn || behind > 0.05 || abs(state.hand - zoneHand) > 1e-6 || state.dates != 0 }

    /// Pushes the crown in and sets the watch right.
    mutating func setRight(takesTime: Bool) {
        guard start != nil, reset == nil, isOff else { return }
        if crown != .pushedIn { pullCrown(to: .pushedIn) }
        movePull(by: 1)
        // Whole days make no difference to the hands, nor whole months to the date.
        reset = Reset(duration: takesTime ? 1.6 : 0, behind: behind,
                      hand: (state.hand - zoneHand).remainder(dividingBy: 24 * 360), dates: state.dates.remainder(dividingBy: 31))
        if !takesTime { goBack(by: 0) }
    }

    private mutating func goBack(by delta: Double) {
        guard var reset else { return }
        reset.elapsed += delta
        let left = reset.duration > 0 ? 1 - Ease.smooth(reset.elapsed / reset.duration) : 0
        state.run += behind - reset.behind * left
        behind = reset.behind * left
        state.hand = zoneHand + reset.hand * left
        state.dates = reset.dates * left
        self.reset = left > 0 ? reset : nil
    }

    // MARK: - Winding

    /// The rotor hangs, and swings as the watch is turned. While it winds, the mainspring holds against it, but less and less as it
    /// slows down, so that it always comes to rest at the bottom.
    private mutating func swing(by delta: Double, view: View) -> Int {
        guard delta > 0 else { return 0 }
        let force = force(over: delta, view: view)
        // The estimates that came with the model: the most that the rotor can wind against, and what the spring asks for.
        let winding = (1.73 + (4.65 - 1.73) * min(max(power, 0), 1)) / 6.37 * Self.gravity
        let count = Int((delta * 480).rounded(.up)), time = delta / Double(count)
        var clicks = 0
        for _ in 0..<count {
            let angle = state.rotor * .pi / 180
            let pull = force.y * sin(angle) - force.x * cos(angle)
            rotorSpeed += Self.rotorPull * pull * time
            rotorSpeed *= exp(-6 * time)
            let resistance = isWinding ? winding * min(1, abs(rotorSpeed) / 8) : 0
            let hold = Self.rotorPull * (0.02 * Self.gravity + resistance) * time
            rotorSpeed = abs(rotorSpeed) > hold ? rotorSpeed - (rotorSpeed < 0 ? -hold : hold) : 0
            guard rotorSpeed != 0 else { continue }
            let wound = state.wound
            clicks += mechanism.turnRotor(&state, by: rotorSpeed * time * 180 / .pi)
            isWinding = state.wound > wound
        }
        return clicks
    }

    /// What pulls on the rotor across the dial, in m/s²: its weight, and the push of being carried round.
    private mutating func force(over delta: Double, view: View) -> SIMD2<Double> {
        // Where the watch is, for someone who carries it in front of them, in the room's directions.
        let place = SIMD3(view.right.z, view.up.z, view.back.z) * Self.arm
        let now = self.place.map { (place - $0) / delta } ?? .zero
        self.place = place
        // A hand's jitter isn't a push.
        let eased = simd_mix(speed, now, SIMD3(repeating: 1 - exp(-delta / 0.05)))
        let push = simd_clamp((eased - speed) / delta, SIMD3(repeating: -Self.hardestPush), SIMD3(repeating: Self.hardestPush))
        speed = eased
        let felt = SIMD3(0, -Self.gravity, 0) - push
        let force = felt.x * view.right + felt.y * view.up + felt.z * view.back
        return [force.x, force.y]
    }

    /// A full mainspring slips in its barrel. It's never let run down, as the watch must go on telling the time.
    private mutating func keepWound() {
        let (empty, full) = limits
        let power = mechanism.power(state), least = empty + (full - empty) * 0.15
        if power > full { state.eased += power - full }
        if power < least { state.wound += (least - power) * 360 }
    }
}
