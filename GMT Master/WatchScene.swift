import AppKit
import Compression
import CryptoKit
import RealityKit
import simd

/// The watch, its lights and its camera, as RealityKit entities. Knows nothing about windows or timing.
@MainActor
final class WatchScene {
    let root = Entity()
    let camera = Entity()
    /// Which watch it is.
    let model: WatchModel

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
    private var shownDate = -1.0
    /// The movement, if it was asked for.
    private let inside: WatchInside?
    var mechanism: Mechanism? { inside?.mechanism }
    /// What stands out, and how it was before.
    private var highlighted: (part: String, plain: [(entity: Entity, model: ModelComponent)])?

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
        let model: WatchModel
        let watch: Entity
        /// What can be seen through the lens over the date.
        let surroundings: [Entity]
        let environment: EnvironmentResource
        let motion: MovementMotion?

        init(model: WatchModel, watch: Entity, parts: WatchParts?, movement: MovementParts?,
             environment: EnvironmentResource) throws {
            self.model = model
            motion = movement?.motion
            self.environment = environment
            try parts?.apply(to: watch)
            surroundings = try Magnifier.surroundings(in: watch)
            let kept: Set = ["Crystal_Cyclops_Mesh"]
            if let movement {
                try WatchInside.prepare(watch, with: movement, kept: kept)
            } else {
                try watch.mergeStillMeshes(moving: Set(Magnifier.handNames + ["Bezel"]), kept: kept)
            }
            self.watch = watch
        }
    }

    private struct Loaded {
        weak var assets: Assets?
    }

    private static var loading: [WatchVersion: Task<Assets, any Error>] = [:]
    /// Kept for as long as some scene uses them.
    private static var loaded: [WatchVersion: Loaded] = [:]
    private let assets: Assets

    /// - Parameters:
    ///   - bundle: the saver's own bundle; `Bundle.main` is the system process hosting it.
    ///   - version: which watch, or the nearest to it that this build has.
    static func load(_ version: WatchVersion, from bundle: Bundle) async throws -> WatchScene {
        let version = version.available(in: bundle)
        if let assets = loaded[version]?.assets { return try WatchScene(assets) }
        let task = loading[version] ?? Task {
            // However it ends, the next start may have to try again.
            defer { loading[version] = nil }
            async let watch = SealedModel.load(version.watch, from: bundle)
            async let parts = SealedModel.loadParts(of: version, from: bundle)
            async let movement = SealedModel.loadMovement(of: version, from: bundle)
            async let environment = StudioLighting.environment()
            let assets = try await Assets(model: version.watch, watch: watch, parts: parts, movement: movement,
                                          environment: environment)
            loaded[version] = Loaded(assets: assets)
            return assets
        }
        loading[version] = task
        let assets = try await task.value
        // Putting a scene together is work too, and the view may have gone by now.
        try Task.checkCancellation()
        return try WatchScene(assets)
    }

    private init(_ assets: Assets) throws {
        self.assets = assets
        model = assets.model
        watch = assets.watch.clone(recursive: true)
        hourHand = try Hand("HourHand", in: watch)
        minuteHand = try Hand("MinuteHand", in: watch)
        secondHand = try Hand("SecondHand", in: watch)
        gmtHand = try Hand("GmtHand", in: watch)
        bezel = try Hand("Bezel", in: watch)
        dateWheel = try Hand("DateWheel", in: watch)
        inside = try assets.motion.map { [watch] in try WatchInside(watch, motion: $0) }

        var light = ImageBasedLightComponent(source: .single(assets.environment), intensityExponent: -20)
        light.inheritsRotation = true
        lights.components.set(light)

        camera.components.set(PerspectiveCameraComponent(near: 0.005, far: 4, fieldOfViewInDegrees: Self.fieldOfView))

        root.addChild(watch)
        root.addChild(lights)
        root.addChild(camera)
        magnifier = try Magnifier(watch: watch, surroundings: assets.surroundings.map { $0.clone(recursive: false) },
                                  light: light, in: root)
        dress(watch, from: lights)
        for part in magnifier.parts { dress(part, from: magnifier.lights) }
    }

    // MARK: - Every frame

    /// - Parameters:
    ///   - aspect: the view's width divided by its height.
    ///   - inside: the movement as it is now, if it's to be seen.
    func apply(_ frame: Frame, framing: Framing, reading: DialReading, aspect: Double, inside: WatchInside.Look? = nil) {
        hourHand.turn(to: reading.hour)
        minuteHand.turn(to: reading.minute)
        secondHand.turn(to: reading.second)
        gmtHand.turn(to: reading.gmt)
        bezel.turn(to: reading.bezel + frame.bezel)
        if reading.date != shownDate {
            shownDate = reading.date
            dateWheel.turn(to: reading.date)
        }
        if let parts = self.inside {
            parts.show(inside)
            magnifier.clearness = inside?.clearness ?? 0
            magnifier.lift = -(inside?.spreading ?? 0) * Layers.distance(of: "Glass") / 1_000
        }

        // Exponents are in stops, so black is a very negative one.
        let exposure = Float(log2(max(frame.light, 1e-6)) + Self.exposure)
        lights.components[ImageBasedLightComponent.self]?.intensityExponent = exposure
        lights.orientation = simd_quatf(angle: Float(frame.lightAngle * .pi / 180), axis: [0, 1, 0])
        setLume(frame.lume)
        place(camera: frame.camera, framing: framing, aspect: aspect)
        look = Magnifier.Look(eye: camera.position, up: camera.orientation.act([0, 1, 0]), light: exposure,
                              lightAngle: frame.lightAngle, lume: shownLume, date: reading.date)
    }

    /// Call after `apply` and just before drawing the scene.
    /// - Returns: what the drawing must wait for.
    func prepare() throws -> [RealityRenderer.MetalEventAction] {
        guard let look else { return [] }
        return try magnifier.update(look)
    }

    // MARK: - The parts

    /// Makes the first look at what the pointer is on as quick as the others. Call for every frame.
    func prepareForPointing() { inside?.prepareShape() }

    /// Which part of an open watch is there.
    /// - Parameters:
    ///   - point: from -1 to 1 across and up the view.
    ///   - reach: how far off a small part may be, in half heights of the view.
    func part(at point: SIMD2<Double>, aspect: Double, reach: Double) -> String? {
        guard let inside else { return nil }
        func part(_ point: SIMD2<Double>) -> String? {
            let ray = SIMD3<Float>(Float(point.x * Framing.halfView * aspect), Float(point.y * Framing.halfView), -1)
            return inside.part(from: camera.position, along: camera.orientation.act(ray))
        }
        if let part = part(point) { return part }
        for distance in [reach / 2, reach] {
            for step in 0..<8 {
                let angle = Double(step) / 4 * .pi
                if let part = part(point + distance * SIMD2(cos(angle) / aspect, sin(angle))) { return part }
            }
        }
        return nil
    }

    /// Makes one part stand out a little.
    func highlight(_ part: String?) {
        guard highlighted?.part != part else { return }
        for (entity, model) in highlighted?.plain ?? [] { entity.components.set(model) }
        highlighted = nil
        guard let part, let inside else { return }
        var plain: [(entity: Entity, model: ModelComponent)] = []
        // The markers' light is for the dark.
        for entity in inside.entities(of: part) where !lumeParts.contains(where: { $0.entity === entity }) {
            guard let model = entity.components[ModelComponent.self] else { continue }
            plain.append((entity, model))
            var lit = model
            lit.materials = model.materials.map { material in
                guard var material = material as? PhysicallyBasedMaterial else { return material }
                material.emissiveColor = .init(color: .white)
                material.emissiveIntensity = material.writesDepth ? 0.12 : 0.03
                return material
            }
            entity.components.set(lit)
        }
        highlighted = (part, plain)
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
                if entity.name == "Crystal_Cyclops_Mesh" { return Finish.lens }
                return Finish.named(name) ?? original
            }
            entity.components.set(model)
            entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: lights))
        }
        for child in entity.children { dress(child, from: lights) }
    }
}

/// The 3D models, encrypted by Tools/seal-model.swift. They're only ever decrypted in memory.
@MainActor
private enum SealedModel {
    /// The system's screen saver process may run for days. Mapped, the file stays readable if an update replaces the saver
    /// meanwhile, and takes no memory of its own.
    private static var sealed: [String: Data] = [:]

    static func load(_ watch: WatchModel, from bundle: Bundle) async throws -> Entity {
        let model = try open(file(watch.fileName, in: bundle))
        if #available(macOS 27.0, *) {
            return try await Entity(from: model, contentType: .realityFile)
        }
        return try await Entity(from: model)
    }

    /// - Returns: nil if there are none, and the model's own are shown.
    static func loadParts(of version: WatchVersion, from bundle: Bundle) async throws -> WatchParts? {
        guard version.hasParts(in: bundle) else { return nil }
        let file = try file(version.partsName, in: bundle)
        // Away from the main thread, which may be drawing meanwhile.
        return try await Task.detached {
            try WatchParts(unpacked(open(file)))
        }.value
    }

    static func loadMovement(of version: WatchVersion, from bundle: Bundle) async throws -> MovementParts? {
        guard version.hasMovement else { return nil }
        let file = try file(version.movementName, in: bundle)
        return try await Task.detached {
            try MovementParts(unpacked(open(file)))
        }.value
    }

    /// NSData can do this too, but leaves several MB behind every time, in a process that may run for days.
    /// - Parameter packed: how many bytes there will be, and the compressed ones.
    nonisolated private static func unpacked(_ packed: Data) throws -> Data {
        guard packed.count > 4 else { throw CocoaError(.fileReadCorruptFile) }
        let count = Int(packed.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        var plain = Data(count: count)
        let written = plain.withUnsafeMutableBytes { plain in
            packed.withUnsafeBytes { packed in
                guard let to = plain.bindMemory(to: UInt8.self).baseAddress,
                      let from = packed.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(to, count, from + 4, packed.count - 4, nil, COMPRESSION_LZMA)
            }
        }
        guard written == count else { throw CocoaError(.fileReadCorruptFile) }
        return plain
    }

    private static func file(_ name: String, in bundle: Bundle) throws -> Data {
        if let file = sealed[name] { return file }
        guard let url = bundle.resource(name, withExtension: "model") else { throw CocoaError(.fileNoSuchFile) }
        let file = try Data(contentsOf: url, options: .mappedIfSafe)
        sealed[name] = file
        return file
    }

    /// Decrypts block by block into pages that go back to the system as soon as RealityKit has read them. All at once, it
    /// would leave twice the size of the model behind in the process.
    nonisolated private static func open(_ sealed: Data) throws -> Data {
        let key = SymmetricKey(data: ModelKey.bytes)
        let blockSize = 65_536, sealedSize = blockSize + 28  // with the nonce and the tag
        let blocks = (sealed.count + sealedSize - 1) / sealedSize
        let size = sealed.count - blocks * 28
        guard size > 0, let pages = mmap(nil, size, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0),
              pages != MAP_FAILED else { throw CocoaError(.fileReadCorruptFile) }
        let model = Data(bytesNoCopy: pages, count: size, deallocator: .unmap)
        for block in 0..<blocks {
            let start = sealed.startIndex + block * sealedSize
            let box = try AES.GCM.SealedBox(combined: sealed[start..<min(start + sealedSize, sealed.endIndex)])
            // Its number, so that no block can stand in for another.
            let plain = try AES.GCM.open(box, using: key, authenticating: Data("\(block)".utf8))
            plain.copyBytes(to: UnsafeMutableRawBufferPointer(start: pages + block * blockSize, count: plain.count))
        }
        return model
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
enum Finish {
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
        case "Brass": brass
        case "Ruby": ruby
        case "Steel_Blued": bluedSteel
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

    static let brass = make(0.88, 0.70, 0.40, metallic: 1, roughness: 0.28)
    static let bluedSteel = make(0.16, 0.28, 0.62, metallic: 1, roughness: 0.22)

    /// Of the bearings: made rubies, polished.
    static let ruby: PhysicallyBasedMaterial = {
        var material = make(0.62, 0.03, 0.14, metallic: 0, roughness: 0.10)
        material.clearcoat = 1.0
        material.clearcoatRoughness = 0.05
        return material
    }()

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
