import Foundation

/// What people can choose, for the screen saver and the wallpaper alike. Each keeps its own.
struct SaverSettings: Equatable {
    var showsClock = true
    /// Whether the bezel can be heard as it turns.
    var playsBezelSound = true
    /// The time zone the bezel is turned to; nil leaves it at 12.
    var secondTimeZoneIdentifier: String?

    var secondPlace: Place? { Place(identifier: secondTimeZoneIdentifier) }

    private static let showsClockKey = "ShowsClock"
    private static let playsBezelSoundKey = "PlaysBezelSound"
    private static let secondTimeZoneKey = "SecondTimeZone"

    static func load(from defaults: UserDefaults?) -> SaverSettings {
        guard let defaults else { return SaverSettings() }
        return SaverSettings(
            showsClock: defaults.object(forKey: showsClockKey) as? Bool ?? true,
            playsBezelSound: defaults.object(forKey: playsBezelSoundKey) as? Bool ?? true,
            secondTimeZoneIdentifier: defaults.string(forKey: secondTimeZoneKey)
        )
    }

    func save(to defaults: UserDefaults?) {
        defaults?.set(showsClock, forKey: Self.showsClockKey)
        defaults?.set(playsBezelSound, forKey: Self.playsBezelSoundKey)
        defaults?.set(secondTimeZoneIdentifier, forKey: Self.secondTimeZoneKey)
    }
}
