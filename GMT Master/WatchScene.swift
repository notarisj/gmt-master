import AppKit
import OSLog
import RealityKit
import simd

/// The watch, its lights and its camera, as RealityKit entities. Knows nothing about windows or timing.
@MainActor
final class WatchScene {
    let root = Entity()
    let camera = Entity()

    private let lights = Entity()
    private let watch: Entity
    private let hourHand: Hand
    private let minuteHand: Hand
    private let secondHand: Hand
    private let gmtHand: Hand
    private let bezel: Hand
    private let dateWheel: Hand
    private let magnifier: Magnifier
    private var look: Magnifier.Look?
    private var lumeParts: [LumePart] = []
    private var shownLume = -1.0
    private var shownDay = 0

    /// A part that turns about the centre of the dial. All are modelled at 12 o'clock, the date wheel at 1.
    @MainActor private struct Hand {
        let entity: Entity

        init(_ name: String, in watch: Entity) throws {
            guard let entity = watch.findEntity(named: name) else { throw WatchSceneError.missingPart(name) }
            self.entity = entity
        }

        /// The model's dial faces along its own y axis, so a positive angle is clockwise.
        func turn(to angle: Double) {
            let wrapped = Float(angle.remainder(dividingBy: 2 * .pi))
            entity.orientation = simd_quatf(angle: wrapped, axis: [0, 1, 0])
        }
    }

    private struct LumePart {
        let entity: Entity
        let materialIndex: Int
    }

    /// The model and studio, read once and shared by every display's copy of the scene.
    @MainActor
    private final class Assets {
        let watch: Entity
        /// What can be seen through the lens over the date.
        let surroundings: [Entity]
        let environment: EnvironmentResource

        init(watch: Entity, environment: EnvironmentResource) throws {
            self.environment = environment
            surroundings = try Magnifier.surroundings(in: watch)
            try watch.mergeStillMeshes(moving: Set(Magnifier.handNames + ["Bezel"]),
                                       kept: ["Crystal_Cyclops_Mesh", "Dial_HourTicks_Mesh"])
            self.watch = watch
        }
    }

    private static var loading: Task<Assets, any Error>?
    /// Kept for as long as some scene uses it.
    private static weak var loaded: Assets?
    private let assets: Assets

    /// - Parameter bundle: the saver's own bundle; `Bundle.main` is the system process hosting it.
    static func load(from bundle: Bundle) async throws -> WatchScene {
        if let loaded { return try WatchScene(loaded) }
        let task = loading ?? Task {
            // However it ends, the next start may have to try again.
            defer { loading = nil }
            async let watch = Entity(contentsOf: ModelFile.url(from: bundle))
            async let environment = StudioLighting.environment()
            let assets = try await Assets(watch: watch, environment: environment)
            loaded = assets
            return assets
        }
        loading = task
        let assets = try await task.value
        // Putting a scene together is work too, and the view may have gone by now.
        try Task.checkCancellation()
        return try WatchScene(assets)
    }

    private init(_ assets: Assets) throws {
        self.assets = assets
        watch = assets.watch.clone(recursive: true)
        hourHand = try Hand("HourHand", in: watch)
        minuteHand = try Hand("MinuteHand", in: watch)
        secondHand = try Hand("SecondHand", in: watch)
        gmtHand = try Hand("GmtHand", in: watch)
        bezel = try Hand("Bezel", in: watch)
        dateWheel = try Hand("DateWheel", in: watch)

        var light = ImageBasedLightComponent(source: .single(assets.environment), intensityExponent: -20)
        light.inheritsRotation = true
        lights.components.set(light)

        camera.components.set(PerspectiveCameraComponent(near: 0.005, far: 2, fieldOfViewInDegrees: Self.fieldOfView))

        root.addChild(watch)
        root.addChild(lights)
        root.addChild(camera)
        magnifier = try Magnifier(watch: watch, surroundings: assets.surroundings.map { $0.clone(recursive: false) },
                                  light: light, in: root)
        dress(watch, from: lights)
        for part in magnifier.parts { dress(part, from: magnifier.lights) }
    }

    // MARK: - Every frame

    /// - Parameter aspect: the view's width divided by its height.
    func apply(_ frame: Frame, framing: Framing, reading: DialReading, aspect: Double) {
        hourHand.turn(to: reading.hour)
        minuteHand.turn(to: reading.minute)
        secondHand.turn(to: reading.second)
        gmtHand.turn(to: reading.gmt)
        bezel.turn(to: reading.bezel + frame.bezel)
        if reading.day != shownDay {
            shownDay = reading.day
            dateWheel.turn(to: Double(reading.day - 1) / 31 * 2 * .pi)
        }

        // Exponents are in stops, so black is a very negative one.
        let exposure = Float(log2(max(frame.light, 1e-6)) + Self.exposure)
        lights.components[ImageBasedLightComponent.self]?.intensityExponent = exposure
        lights.orientation = simd_quatf(angle: Float(frame.lightAngle * .pi / 180), axis: [0, 1, 0])
        setLume(frame.lume)
        place(camera: frame.camera, framing: framing, aspect: aspect)
        look = Magnifier.Look(eye: camera.position, up: camera.orientation.act([0, 1, 0]), light: exposure,
                              lightAngle: frame.lightAngle, lume: shownLume, day: reading.day)
    }

    /// Call after `apply` and just before drawing the scene.
    /// - Returns: what the drawing must wait for.
    func prepare() throws -> [RealityRenderer.MetalEventAction] {
        guard let look else { return [] }
        return try magnifier.update(look)
    }

    // MARK: - Camera

    /// Vertical, in degrees. Long, like a product photographer's lens, so the case isn't distorted.
    private static let fieldOfView = Float(atan(Framing.halfView) * 2 * 180 / .pi)
    private static let exposure = 0.0

    private func place(camera pose: CameraPose, framing: Framing, aspect: Double) {
        let orientation = Framing.orientation(of: pose)
        let distance = pose.distance * framing.distance
        let halfHeight = distance * Framing.halfView
        let position = pose.target + orientation.act(
            [framing.shift.x * halfHeight * aspect, framing.shift.y * halfHeight, distance]
        )
        camera.position = SIMD3<Float>(position)
        camera.orientation = simd_quatf(ix: Float(orientation.imag.x), iy: Float(orientation.imag.y),
                                        iz: Float(orientation.imag.z), r: Float(orientation.real))
    }

    // MARK: - Luminous markers

    private func setLume(_ amount: Double) {
        // Each change replaces materials, so skip steps too small to see.
        let amount = (amount * 200).rounded() / 200
        guard amount != shownLume else { return }
        shownLume = amount
        for part in lumeParts {
            guard var model = part.entity.components[ModelComponent.self],
                  var material = model.materials[part.materialIndex] as? PhysicallyBasedMaterial else { continue }
            material.emissiveIntensity = Float(amount) * 1.1
            model.materials[part.materialIndex] = material
            part.entity.components.set(model)
        }
    }

    // MARK: - Materials

    /// Replaces the exported placeholder materials, by name, with physical ones, and lights every part.
    private func dress(_ entity: Entity, from lights: Entity) {
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.enumerated().map { index, original in
                let name = (original as? PhysicallyBasedMaterial)?.name ?? ""
                if name == "Lume" { lumeParts.append(LumePart(entity: entity, materialIndex: index)) }
                // Modelled in the dial's black, which hides them.
                if entity.name == "Dial_HourTicks_Mesh" { return Finish.print }
                if entity.name == "Crystal_Cyclops_Mesh" { return Finish.lens }
                return Finish.named(name) ?? original
            }
            entity.components.set(model)
            entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: lights))
        }
        for child in entity.children { dress(child, from: lights) }
    }
}

extension Bundle {
    /// One of the watch's files. The screen saver has them; the app that contains it uses the same ones.
    func resource(_ name: String, withExtension type: String) -> URL? {
        if let url = url(forResource: name, withExtension: type) { return url }
        return builtInPlugInsURL.flatMap { Bundle(url: $0.appending(path: "GMT Master Screen Saver.appex")) }?
            .url(forResource: name, withExtension: type)
    }
}

/// A copy of the model that belongs to this process alone.
///
/// The system's screen saver process may run for days, and RealityKit remembers files by their path. If an update
/// replaced the saver meanwhile, the model could no longer be loaded and the screen stayed black.
enum ModelFile {
    @MainActor private static var copy: URL?

    @MainActor
    static func url(from bundle: Bundle) throws -> URL {
        let files = FileManager.default
        if let copy, files.fileExists(atPath: copy.path) { return copy }
        guard let original = bundle.resource("Rolex", withExtension: "reality") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let folder = files.temporaryDirectory.appending(path: "GMT Master Model", directoryHint: .isDirectory)
        removeOldCopies(in: folder)
        do {
            // Never the same path twice. On the same disk a copy takes no time and no space.
            let place = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try files.createDirectory(at: place, withIntermediateDirectories: true)
            let url = place.appending(path: original.lastPathComponent)
            try files.copyItem(at: original, to: url)
            copy = url
            return url
        } catch {
            Logger.saver.error("Couldn't copy the model: \(error.localizedDescription, privacy: .public)")
            return original
        }
    }

    /// Those of processes that have ended. One still running that needs its copy again makes a new one.
    private static func removeOldCopies(in folder: URL) {
        let files = FileManager.default
        let places = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])
        for place in places ?? [] {
            let made = try? place.resourceValues(forKeys: [.creationDateKey]).creationDate
            if let made, made.timeIntervalSinceNow < -86_400 { try? files.removeItem(at: place) }
        }
    }
}

enum WatchSceneError: LocalizedError {
    case missingPart(String)

    var errorDescription: String? {
        switch self {
        case .missingPart(let name): "The watch model has no part named \(name)."
        }
    }
}

/// The finishes of the watch.
@MainActor
private enum Finish {
    static func named(_ name: String) -> PhysicallyBasedMaterial? {
        switch name {
        case "Steel_Polished": polishedSteel
        case "Steel_Brushed": brushedSteel
        case "Platinum": platinum
        case "Ceramic_Black": ceramic
        case "Dial_Black": dial
        case "Lacquer_Green": green
        case "Print_White": print
        case "Lume": lume
        case "DateWheel_White": dateWheel
        case "DateWheel_Ink": dateInk
        case "Rehaut_Steel": innerRing
        case "Sapphire": sapphire
        default: nil
        }
    }

    private static func make(_ red: Double, _ green: Double, _ blue: Double, metallic: Float,
                             roughness: Float) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: NSColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        material.metallic = .init(floatLiteral: metallic)
        material.roughness = .init(floatLiteral: roughness)
        material.faceCulling = .none
        return material
    }

    static let polishedSteel = make(0.76, 0.77, 0.785, metallic: 1, roughness: 0.12)
    static let brushedSteel = make(0.62, 0.63, 0.645, metallic: 1, roughness: 0.32)
    static let platinum = make(0.86, 0.86, 0.85, metallic: 1, roughness: 0.38)
    static let innerRing = make(0.62, 0.63, 0.65, metallic: 1, roughness: 0.22)
    static let print = make(0.90, 0.90, 0.88, metallic: 0, roughness: 0.6)
    static let dateWheel = make(0.93, 0.93, 0.91, metallic: 0, roughness: 0.6)
    static let dateInk = make(0.02, 0.02, 0.02, metallic: 0, roughness: 0.6)
    static let green = make(0.02, 0.42, 0.18, metallic: 0, roughness: 0.3)

    static let ceramic: PhysicallyBasedMaterial = {
        var material = make(0.03, 0.03, 0.035, metallic: 0, roughness: 0.16)
        material.clearcoat = 1.0
        material.clearcoatRoughness = 0.04
        return material
    }()

    /// Black lacquer, kept matt so the printing stays readable.
    static let dial: PhysicallyBasedMaterial = {
        var material = make(0.012, 0.012, 0.014, metallic: 0, roughness: 0.55)
        material.specular = 0.12
        return material
    }()

    /// Chromalight: off-white by day, blue in the dark.
    static let lume: PhysicallyBasedMaterial = {
        var material = make(0.90, 0.92, 0.88, metallic: 0, roughness: 0.55)
        material.emissiveColor = .init(color: NSColor(srgbRed: 0.16, green: 0.60, blue: 1, alpha: 1))
        material.emissiveIntensity = 0
        return material
    }()

    /// The lens isn't coated, so it reflects like plain sapphire.
    static let lens: PhysicallyBasedMaterial = {
        var material = sapphire
        material.specular = 0.2
        return material
    }()

    /// Nearly nothing but its reflections, as if anti-reflective coated.
    static let sapphire: PhysicallyBasedMaterial = {
        var material = make(1, 1, 1, metallic: 0, roughness: 0.02)
        material.blending = .transparent(opacity: 0.0)
        material.specular = 0.10
        // The lens is a closed shape: draw only its outside, and never let it hide its own far side.
        material.faceCulling = .back
        material.writesDepth = false
        return material
    }()
}
