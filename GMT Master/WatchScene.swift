import AppKit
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
    private var lumeParts: [LumePart] = []
    private var shownLume = -1.0
    private var shownDay = 0

    /// A part that turns about the centre of the dial, on top of the rotation it was modelled with.
    @MainActor private struct Hand {
        let entity: Entity
        let rest: simd_quatf

        init(_ name: String, in watch: Entity) throws {
            guard let entity = watch.findEntity(named: name) else { throw WatchSceneError.missingPart(name) }
            self.entity = entity
            rest = entity.orientation
        }

        /// The model's dial faces along its own y axis, so a positive angle is clockwise.
        func turn(to angle: Double) {
            let wrapped = Float(angle.remainder(dividingBy: 2 * .pi))
            entity.orientation = simd_quatf(angle: wrapped, axis: [0, 1, 0]) * rest
        }
    }

    private struct LumePart {
        let entity: Entity
        let materialIndex: Int
        let isGreen: Bool
    }

    /// The model and studio, read once and shared by every display's copy of the scene.
    private static var assets: Task<(watch: Entity, environment: EnvironmentResource), any Error>?

    /// - Parameter bundle: the saver's own bundle; `Bundle.main` is the system process hosting it.
    static func load(from bundle: Bundle) async throws -> WatchScene {
        let task = assets ?? Task {
            async let watch = Entity(named: "Rolex", in: bundle)
            async let environment = StudioLighting.environment()
            return try await (watch, environment)
        }
        assets = task
        do {
            let (watch, environment) = try await task.value
            return try WatchScene(watch: watch.clone(recursive: true), environment: environment)
        } catch {
            // Let the next start try again.
            assets = nil
            throw error
        }
    }

    private init(watch: Entity, environment: EnvironmentResource) throws {
        self.watch = watch
        hourHand = try Hand("HourHand", in: watch)
        minuteHand = try Hand("MinuteHand", in: watch)
        secondHand = try Hand("SecondHand", in: watch)
        gmtHand = try Hand("GmtHand", in: watch)
        bezel = try Hand("Bezel", in: watch)
        dateWheel = try Hand("DateCircle", in: watch)

        var light = ImageBasedLightComponent(source: .single(environment), intensityExponent: -20)
        light.inheritsRotation = true
        lights.components.set(light)

        camera.components.set(PerspectiveCameraComponent(near: 0.005, far: 2, fieldOfViewInDegrees: Self.fieldOfView))

        root.addChild(watch)
        root.addChild(lights)
        root.addChild(camera)
        dress(watch, isLume: false)
    }

    /// The bezel was modelled with 11 at the top; this brings its triangle to 12 o'clock.
    private static let bezelZero = 11.0 / 24 * 2 * Double.pi

    // MARK: - Every frame

    /// - Parameter aspect: the view's width divided by its height.
    func apply(_ frame: Frame, reading: DialReading, aspect: Double) {
        hourHand.turn(to: reading.hour)
        minuteHand.turn(to: reading.minute)
        secondHand.turn(to: reading.second)
        gmtHand.turn(to: reading.gmt)
        bezel.turn(to: frame.bezel + Self.bezelZero)
        if reading.day != shownDay {
            shownDay = reading.day
            dateWheel.turn(to: Double(reading.day - 1) / 31 * 2 * .pi)
        }

        // Exponents are in stops, so black is a very negative one.
        lights.components[ImageBasedLightComponent.self]?.intensityExponent = Float(log2(max(frame.light, 1e-6)) + Self.exposure)
        lights.orientation = simd_quatf(angle: Float(frame.lightAngle * .pi / 180), axis: [0, 1, 0])
        setLume(frame.lume)
        place(camera: frame.camera, side: frame.side, aspect: aspect)
    }

    // MARK: - Camera

    /// Vertical, in degrees. Long, like a product photographer's lens, so the case isn't distorted.
    private static let fieldOfView: Float = 24
    private static let exposure = 0.0

    private func place(camera pose: CameraPose, side: Shot.Side, aspect: Double) {
        func rotation(_ degrees: Double, _ axis: SIMD3<Double>) -> simd_quatd {
            simd_quatd(angle: degrees * .pi / 180, axis: axis)
        }
        let orientation = rotation(pose.yaw, [0, 1, 0]) * rotation(-pose.pitch, [1, 0, 0]) * rotation(pose.roll, [0, 0, 1])

        // On a narrow screen step back until the watch still fits its share of the width.
        let distance = pose.distance * max(1, 1.5 / aspect)
        let halfHeight = distance * tan(Double(Self.fieldOfView) / 2 * .pi / 180)
        // Slide the whole camera sideways: the watch moves to a fifth of the width from the middle.
        let slide = halfHeight * aspect * 0.40 * (side == .left ? 1 : -1)

        let position = pose.target + orientation.act([slide, 0, distance])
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
            material.emissiveIntensity = Float(amount) * (part.isGreen ? 0.35 : 1.1)
            model.materials[part.materialIndex] = material
            part.entity.components.set(model)
        }
    }

    // MARK: - Materials

    /// Replaces the exported placeholder materials, by name, with physical ones, and lights every part from the studio.
    private func dress(_ entity: Entity, isLume: Bool) {
        // Applied markers are the SUBD_3 parts; each hand carries its own insert. The rest of the white is printing.
        let holdsLume = isLume || entity.name.hasPrefix("SUBD_3_") || entity.name.hasSuffix("Hand")

        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.enumerated().map { index, original in
                let name = (original as? PhysicallyBasedMaterial)?.name ?? ""
                if name == "White", holdsLume {
                    lumeParts.append(LumePart(entity: entity, materialIndex: index, isGreen: false))
                    return Finish.lume
                }
                // The line of print reading GMT-MASTER II is green on the watch with the green hand.
                if entity.name == Self.modelNamePrint { return Finish.greenPrint }
                return Finish.named(name) ?? original
            }
            entity.components.set(model)
            entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: lights))
        }
        for child in entity.children { dress(child, isLume: holdsLume) }
    }

    private static let modelNamePrint = "Mesh_015"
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
private enum Finish {
    static func named(_ name: String) -> PhysicallyBasedMaterial? {
        switch name {
        case "Gold_Rose_Clean": polishedSteel
        case "Gold_Rose_Clean_scretch": brushedSteel
        case "Gold_Rose_Clean_001": platinum
        case "black_basel", "red": ceramic
        case "black_dial": dial
        case "GreenHand": green
        case "White": print
        case "wheel_white": dateWheel
        case "black_dial_001": dateInk
        case "Material__2125666264": innerRing
        case "Glass", "Glass_Clear": sapphire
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
    static let greenPrint = make(0.05, 0.55, 0.25, metallic: 0, roughness: 0.6)

    static let ceramic: PhysicallyBasedMaterial = {
        var material = make(0.03, 0.03, 0.035, metallic: 0, roughness: 0.16)
        material.clearcoat = 1.0
        material.clearcoatRoughness = 0.04
        return material
    }()

    /// Black lacquer. Low specular: the model's dial has uneven normals that a glossy finish would show.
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
