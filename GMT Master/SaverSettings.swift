import Foundation

/// What people can choose, for the screen saver and the wallpaper alike. Each keeps its own.
struct SaverSettings: Equatable {
    var showsClock = true
    /// The 24-hour hand's time zone; nil follows the Mac.
    var gmtTimeZoneIdentifier: String?

    var gmtTimeZone: TimeZone? { gmtTimeZoneIdentifier.flatMap(TimeZone.init(identifier:)) }

    private static let showsClockKey = "ShowsClock"
    private static let gmtTimeZoneKey = "GMTTimeZone"

    static func load(from defaults: UserDefaults?) -> SaverSettings {
        guard let defaults else { return SaverSettings() }
        return SaverSettings(
            showsClock: defaults.object(forKey: showsClockKey) as? Bool ?? true,
            gmtTimeZoneIdentifier: defaults.string(forKey: gmtTimeZoneKey)
        )
    }

    func save(to defaults: UserDefaults?) {
        defaults?.set(showsClock, forKey: Self.showsClockKey)
        defaults?.set(gmtTimeZoneIdentifier, forKey: Self.gmtTimeZoneKey)
    }
}
