import Foundation

/// What people can choose, for the screen saver and the wallpaper alike. Each keeps its own.
struct SaverSettings: Equatable {
    var showsClock = true
    /// Whether the bezel can be heard as it turns.
    var playsBezelSound = true
    /// The time zone the bezel is turned to; nil leaves it at 12.
    var secondTimeZoneIdentifier: String?
    /// Seconds before the camera moves to another view.
    var shotDuration = Self.standardShotDuration
    /// An NTP server to take the time from; empty for this Mac's clock.
    var timeServer = ""
    /// Which watch to show, and how finely.
    var version = WatchVersion()

    static let standardShotDuration = 45
    /// The bezel needs the first 15 seconds of its shot, and the lights go down in the last 4.
    static let shotDurations = [20, standardShotDuration, 60, 120, 300]

    var secondPlace: Place? { Place(identifier: secondTimeZoneIdentifier) }

    private static let showsClockKey = "ShowsClock"
    private static let playsBezelSoundKey = "PlaysBezelSound"
    private static let secondTimeZoneKey = "SecondTimeZone"
    private static let shotDurationKey = "ShotDuration"
    private static let timeServerKey = "TimeServer"
    private static let watchKey = "Watch"
    private static let isDetailedKey = "HighDetail"

    static func load(from defaults: UserDefaults?) -> SaverSettings {
        guard let defaults else { return SaverSettings() }
        let shotDuration = defaults.integer(forKey: shotDurationKey)
        return SaverSettings(
            showsClock: defaults.object(forKey: showsClockKey) as? Bool ?? true,
            playsBezelSound: defaults.object(forKey: playsBezelSoundKey) as? Bool ?? true,
            secondTimeZoneIdentifier: defaults.string(forKey: secondTimeZoneKey),
            shotDuration: shotDurations.contains(shotDuration) ? shotDuration : standardShotDuration,
            timeServer: defaults.string(forKey: timeServerKey) ?? "",
            version: WatchVersion(
                watch: defaults.string(forKey: watchKey).flatMap(WatchModel.init) ?? .gmtMaster,
                isDetailed: defaults.bool(forKey: isDetailedKey)
            )
        )
    }

    func save(to defaults: UserDefaults?) {
        defaults?.set(showsClock, forKey: Self.showsClockKey)
        defaults?.set(playsBezelSound, forKey: Self.playsBezelSoundKey)
        defaults?.set(secondTimeZoneIdentifier, forKey: Self.secondTimeZoneKey)
        defaults?.set(shotDuration, forKey: Self.shotDurationKey)
        defaults?.set(timeServer.trimmingCharacters(in: .whitespaces), forKey: Self.timeServerKey)
        defaults?.set(version.watch.rawValue, forKey: Self.watchKey)
        defaults?.set(version.isDetailed, forKey: Self.isDetailedKey)
    }
}
