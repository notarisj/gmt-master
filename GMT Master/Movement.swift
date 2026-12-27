import Foundation

/// The angles of everything that moves on the dial, in radians clockwise from 12 o'clock.
struct DialReading: Equatable {
    var hour: Double
    var minute: Double
    var second: Double
    var gmt: Double
    /// Day of the month, 1...31, shown by the date wheel.
    var day: Int
}

/// Turns a moment in time into hand positions, the way the real movement does.
enum Movement {
    /// The watch beats 28,800 times an hour: the seconds hand takes eight small steps a second.
    static let beatsPerSecond = 8.0
    /// The part of each beat the seconds hand spends moving; it rests for the remainder.
    private static let beatTravel = 0.55

    private static let turn = 2 * Double.pi

    /// - Parameters:
    ///   - date: the moment to show.
    ///   - setting: seconds by which the hour, minute and 24-hour hands are off, while the watch is being set.
    ///   - local: the time zone of the hour hand and the date.
    ///   - gmt: the time zone of the 24-hour hand.
    static func reading(at date: Date, setting: TimeInterval = 0, local: TimeZone, gmt: TimeZone) -> DialReading {
        let localTime = clock(at: date, in: local)
        let gmtTime = clock(at: date, in: gmt)
        let shownLocal = localTime.secondsOfDay + setting
        let shownGMT = gmtTime.secondsOfDay + setting

        return DialReading(
            hour: shownLocal / 43_200 * turn,
            minute: shownLocal / 3_600 * turn,
            second: beat(localTime.secondsOfDay.truncatingRemainder(dividingBy: 60)) / 60 * turn,
            gmt: shownGMT / 86_400 * turn,
            day: localTime.day
        )
    }

    /// How far the hands must travel to go from 10:10, the classic display position, to `date` by the shortest way.
    static func settingOffset(at date: Date, local: TimeZone) -> TimeInterval {
        let display = 10.0 * 3_600 + 10 * 60
        let now = clock(at: date, in: local).secondsOfDay
        return (display - now).remainder(dividingBy: 43_200)
    }

    /// Seconds quantised to beats, with a quick eased step instead of a jump.
    private static func beat(_ seconds: Double) -> Double {
        let beats = seconds * beatsPerSecond
        let whole = beats.rounded(.down)
        let step = Ease.smooth((beats - whole) / beatTravel)
        return (whole + step) / beatsPerSecond
    }

    /// Always Gregorian: the date wheel has 31 days whatever calendar the Mac uses.
    /// Reads the clock's components, not the time since midnight, so daylight saving days are right.
    private static func clock(at date: Date, in zone: TimeZone) -> (secondsOfDay: Double, day: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.day, .hour, .minute, .second, .nanosecond], from: date)
        let whole = (c.hour ?? 0) * 3_600 + (c.minute ?? 0) * 60 + (c.second ?? 0)
        return (Double(whole) + Double(c.nanosecond ?? 0) / 1e9, c.day ?? 1)
    }
}

enum Ease {
    /// 0 to 1 with no velocity or acceleration at either end.
    static func smooth(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    /// The same curve between two moments.
    static func smooth(_ t: Double, from start: Double, to end: Double) -> Double {
        smooth((t - start) / (end - start))
    }
}
