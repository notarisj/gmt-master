import Foundation
import simd

/// The watches there are to choose from.
enum WatchModel: String, CaseIterable, Identifiable, Sendable {
    case gmtMaster = "GMTMaster"
    /// The one in the folder Sample Watch.
    case gmtAutomatic = "GMTAutomatic"

    var id: Self { self }

    var name: String {
        switch self {
        case .gmtMaster: "GMT-Master"
        case .gmtAutomatic: "GMT Automatic"
        }
    }

    /// What its files begin with. Tools/seal-model.swift makes them.
    var fileName: String {
        switch self {
        case .gmtMaster: "Watch"
        case .gmtAutomatic: "SampleWatch"
        }
    }

    /// Not every build has them all.
    static func available(in bundle: Bundle) -> [WatchModel] {
        allCases.filter { bundle.hasModel($0.fileName) }
    }
}

/// A watch at one of its levels of detail.
struct WatchVersion: Hashable, Sendable {
    var watch = WatchModel.gmtMaster
    /// Whether the metal and the markers have several times the triangles.
    var isDetailed = false
    /// Whether its movement comes with it, for someone to look at. Only the app has any.
    var hasMovement = false

    var movementName: String { watch.fileName + "Movement" + (isDetailed ? "Detail" : "") }

    /// Whether there is a movement for this watch.
    static func hasMovement(_ watch: WatchModel, in bundle: Bundle) -> Bool {
        bundle.hasModel(WatchVersion(watch: watch).movementName)
    }

    var partsName: String { watch.fileName + (isDetailed ? "Detail" : "Parts") }

    /// Whether there are parts to put in place of the model's own.
    func hasParts(in bundle: Bundle) -> Bool { bundle.hasModel(partsName) }

    /// Whether this watch has High detail.
    func hasDetail(in bundle: Bundle) -> Bool {
        let nearest = available(in: bundle)
        return WatchVersion(watch: nearest.watch, isDetailed: true).hasParts(in: bundle)
    }

    /// The nearest to it that this build has.
    func available(in bundle: Bundle) -> WatchVersion {
        let all = WatchModel.available(in: bundle)
        let watch = all.contains(watch) ? watch : all.first ?? watch
        let isDetailed = isDetailed && WatchVersion(watch: watch, isDetailed: true).hasParts(in: bundle)
        return WatchVersion(
            watch: watch, isDetailed: isDetailed,
            hasMovement: hasMovement && bundle.hasModel(WatchVersion(watch: watch, isDetailed: isDetailed).movementName)
        )
    }
}

extension Bundle {
    /// One of the watch's files. The screen saver has them; the app that contains it uses the same ones.
    func resource(_ name: String, withExtension type: String) -> URL? {
        if let url = url(forResource: name, withExtension: type) { return url }
        return builtInPlugInsURL.flatMap { Bundle(url: $0.appending(path: "GMT Master Screen Saver.appex")) }?
            .url(forResource: name, withExtension: type)
    }

    /// An empty file stands for none, as Xcode wants one.
    fileprivate func hasModel(_ name: String) -> Bool {
        let file = resource(name, withExtension: "model")
        return ((try? file?.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) > 0
    }
}

// MARK: - Outlines

/// Points around the outside of a watch, in metres: x towards 3 o'clock, y towards 12, z out of the dial.
struct WatchOutline: Sendable {
    struct Point: Sendable {
        var position: SIMD3<Double>
        var isDial = false
    }

    let points: [Point]

    /// - Parameters:
    ///   - bezel: how far it is from the middle, and the heights of its front and back.
    ///   - crown: how far its end is from the middle, half its width, and the height of its middle.
    ///   - ring: half the width, then height and depth, going round the case and bracelet.
    private init(bezel: (radius: Double, front: Double, back: Double), crown: (end: Double, half: Double, height: Double),
                 ring: [(half: Double, y: Double, z: Double)]) {
        let round = (0..<24).flatMap { step -> [Point] in
            let angle = Double(step) / 24 * 2 * .pi
            return [bezel.front, bezel.back].map {
                Point(position: [bezel.radius * cos(angle), bezel.radius * sin(angle), $0], isDial: true)
            }
        }
        let end = [crown.half, -crown.half].flatMap { offset in
            [Point(position: [crown.end, offset, crown.height], isDial: true),
             Point(position: [crown.end, 0, crown.height + offset], isDial: true)]
        }
        points = round + end + ring.flatMap { half, y, z in
            [Point(position: [half, y, z]), Point(position: [-half, y, z])]
        }
    }

    static func of(_ watch: WatchModel) -> WatchOutline {
        switch watch {
        case .gmtMaster: gmtMaster
        case .gmtAutomatic: gmtAutomatic
        }
    }

    // Tools/check-model.swift works these out for a new model.

    private static let gmtMaster = WatchOutline(
        bezel: (0.0201, 0.0016, -0.0027),
        crown: (0.0238, 0.0033, -0.0052),
        ring: [
            (0.0105, 0.0241, -0.0025), (0.0105, 0.0241, -0.0093), (0.0100, 0.0288, -0.0068), (0.0100, 0.0310, -0.0140),
            (0.0092, 0.0350, -0.0230), (0.0092, 0.0350, -0.0310), (0.0075, 0.0335, -0.0400), (0.0075, 0.0282, -0.0490),
            (0.0084, 0.0200, -0.0540), (0.0084, 0.0095, -0.0562), (0.0084, -0.0130, -0.0562), (0.0084, -0.0240, -0.0530),
            (0.0084, -0.0240, -0.0462), (0.0075, -0.0295, -0.0493), (0.0075, -0.0342, -0.0400), (0.0092, -0.0356, -0.0310),
            (0.0092, -0.0350, -0.0215), (0.0100, -0.0310, -0.0140), (0.0100, -0.0288, -0.0068), (0.0105, -0.0241, -0.0093),
            (0.0105, -0.0241, -0.0025),
        ]
    )

    private static let gmtAutomatic = WatchOutline(
        bezel: (0.0204, 0.0016, -0.0024),
        crown: (0.0237, 0.0030, -0.0059),
        ring: [
            (0.0142, 0.0309, -0.0172), (0.0145, 0.0287, -0.0102), (0.0142, 0.0262, -0.0069), (0.0165, 0.0235, -0.0049),
            (0.0204, 0.0158, -0.0024), (0.0204, -0.0158, -0.0024), (0.0165, -0.0235, -0.0049), (0.0142, -0.0262, -0.0069),
            (0.0145, -0.0287, -0.0102), (0.0142, -0.0309, -0.0172), (0.0096, -0.0309, -0.0288), (0.0092, -0.0271, -0.0405),
            (0.0087, -0.0204, -0.0498), (0.0088, -0.0128, -0.0553), (0.0088, -0.0042, -0.0581), (0.0083, 0.0042, -0.0581),
            (0.0084, 0.0123, -0.0554), (0.0087, 0.0207, -0.0494), (0.0092, 0.0271, -0.0405), (0.0096, 0.0309, -0.0288),
        ]
    )
}
