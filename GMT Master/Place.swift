import Foundation

/// A city whose time the bezel can show.
struct Place: Identifiable, Hashable {
    /// The time zone's identifier, such as "Europe/Athens".
    let id: String
    let city: String
    let country: String?

    /// "Athens, Greece".
    var name: String {
        guard let country, country != city else { return city }
        return "\(city), \(country)"
    }

    /// "Greece – Athens", so that a list sorts by country.
    var listName: String {
        guard let country, country != city else { return city }
        return "\(country) – \(city)"
    }

    /// The part of the world, as time zones are grouped: "Europe".
    var region: String { id.split(separator: "/").first.map(String.init) ?? id }

    init(id: String, city: String, country: String?) {
        self.id = id
        self.city = city
        self.country = country
    }

    /// Nil if this isn't a time zone the system knows.
    init?(identifier: String?) {
        guard let identifier, let zone = TimeZone(identifier: identifier) else { return nil }
        self = Self.byIdentifier[identifier]
            ?? Place(id: identifier, city: Self.cityName(of: zone, using: DateFormatter()), country: nil)
    }

    static let greenwich = Place(id: "GMT", city: "Greenwich Mean Time", country: nil)

    /// Every country's cities, by region, sorted for reading.
    static let regions: [(name: String, places: [Place])] = Dictionary(grouping: all, by: \.region)
        .map { name, places in
            (name, places.sorted { $0.listName.localizedStandardCompare($1.listName) == .orderedAscending })
        }
        .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }

    private static let byIdentifier = Dictionary(([greenwich] + all).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// The system's own table of time zones by country, or without it, every zone by city alone.
    private static let all: [Place] = {
        let formatter = DateFormatter()
        let table = (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? ""
        let places = table.split(separator: "\n").compactMap { line -> Place? in
            let fields = line.split(separator: "\t")
            guard !line.hasPrefix("#"), fields.count >= 3, let zone = TimeZone(identifier: String(fields[2])) else { return nil }
            return Place(id: String(fields[2]), city: cityName(of: zone, using: formatter),
                         country: Locale.current.localizedString(forRegionCode: String(fields[0])))
        }
        guard places.isEmpty else { return places }
        return TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }.compactMap { identifier in
            TimeZone(identifier: identifier).map {
                Place(id: identifier, city: cityName(of: $0, using: formatter), country: nil)
            }
        }
    }()

    private static func cityName(of zone: TimeZone, using formatter: DateFormatter) -> String {
        formatter.dateFormat = "VVV"
        formatter.timeZone = zone
        return formatter.string(from: Date())
    }
}
