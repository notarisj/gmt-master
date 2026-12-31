import CoreGraphics
import Metal
import RealityKit
import simd

/// The lens over the date, bending what lies under it.
///
/// RealityKit's transparent materials don't refract. So the dial under the lens is drawn on its own, from where the
/// camera stands. The lens then shows that picture, each of its points looking up what a thin lens would show there.
/// Following the light exactly through so strong a dome smears the date from the side, where most shots are taken.
///
/// The picture has a small scene of its own, and is drawn again only when it would look different: mostly while the
/// seconds hand passes. Drawing the whole watch twice, every frame, would take four times the processor's work.
@MainActor
final class Magnifier {
    /// What the picture depends on.
    struct Look {
        /// The camera's place, and which way is up for it.
        var eye: SIMD3<Float>
        var up: SIMD3<Float>
        /// The brightness, in stops, and the direction, in degrees, of the studio's light.
        var light: Float
        var lightAngle: Double
        var lume: Double
        /// The angle of the date wheel.
        var date: Double
    }

    private struct Canvas {
        let texture: LowLevelTexture
        let material: UnlitMaterial
    }

    // The picture's own scene.
    private let renderer: RealityRenderer
    private let camera = Entity()
    let lights = Entity()
    /// Everything in it that needs materials and light.
    private(set) var parts: [Entity] = []
    private var hands: [Hand] = []
    /// The picture on show, and one to draw the next in: the GPU may still be reading the first.
    private var canvases: [Canvas]
    private let picture = Entity()
    private var drawn: Look?
    /// Lets the watch's own drawing wait for the picture, as each renderer has its own queue.
    private let isDrawn: any MTLEvent
    private var drawings: UInt64 = 0
    /// How far the glass has been taken off the dial, in metres. The lens then has nothing left to enlarge.
    var lift = 0.0 {
        didSet {
            guard lift != oldValue else { return }
            picture.position.z = Self.height + Float(lift)
            fade()
        }
    }
    /// How far the dial can be seen through, 0 to 1. The picture shows a solid one, so it goes.
    var clearness = 0.0 {
        didSet { if clearness != oldValue { fade() } }
    }
    private var opacity = 1.0

    // The lens in the watch's scene.
    private let mesh: LowLevelMesh
    private var vertices: [Vertex]
    private var tracedEye: SIMD3<Float>?
    private let centre: SIMD3<Float>
    /// Half the lens's length and width.
    private let reach: SIMD2<Float>
    /// Half the width of the picture.
    private let radius: Float

    private struct Vertex {
        var position: SIMD3<Float>
        var place: SIMD2<Float> = .zero
    }

    /// A turning part of the watch and its copy.
    private struct Hand {
        let original: Entity
        let copy: Entity
        var drawnAngle: Float = .infinity

        /// Clockwise from 12, in degrees.
        @MainActor var angle: Float {
            let turn = original.orientation
            return 2 * atan2(turn.imag.y, turn.real) * 180 / .pi
        }
    }

    private static let resolution = 512
    /// Just under the lens's own surface, which adds the reflections.
    private static let height: Float = -0.000004
    /// In the middle. A real one's 2.5 is too much for a picture in which the lens is a detail.
    private static let magnification: Float = 1.25
    /// How far the date slides under the lens at an angle: 1 as it would without the glass, 0 not at all.
    private static let slide: Float = 0.85
    /// The date's height above the dial, in metres.
    private static let date: Float = -0.0004

    static let handNames = ["HourHand", "MinuteHand", "SecondHand", "GmtHand", "DateWheel"]
    /// What else can be seen through the lens.
    private static let partNames = [
        "Dial_Base_Mesh", "Dial_HourTicks_Mesh", "Dial_Print_Mesh", "Marker_Frames_Mesh", "Marker_Lumes_Mesh",
        "Rehaut_Mesh", "Crystal_Glass_Mesh",
    ]

    /// Copies of what can be seen through the lens, besides the hands.
    static func surroundings(in watch: Entity) throws -> [Entity] {
        try partNames.map { name in
            guard let original = watch.findEntity(named: name) else { throw WatchSceneError.missingPart(name) }
            let copy = original.clone(recursive: false)
            copy.setTransformMatrix(original.transformMatrix(relativeTo: nil), relativeTo: nil)
            return copy
        }
    }

    /// - Parameters:
    ///   - watch: the model.
    ///   - surroundings: copies of what lies under the lens.
    ///   - light: the studio, copied for the picture's scene.
    ///   - root: the watch's scene, whose z axis points out of the dial.
    init(watch: Entity, surroundings: [Entity], light: ImageBasedLightComponent, in root: Entity) throws {
        func part(_ name: String) throws -> Entity {
            guard let entity = watch.findEntity(named: name) else { throw WatchSceneError.missingPart(name) }
            return entity
        }
        let lens = try part("Crystal_Cyclops_Mesh")
        guard let model = lens.components[ModelComponent.self], let device = MTLCreateSystemDefaultDevice(),
              let event = device.makeEvent() else { throw WatchSceneError.missingPart(lens.name) }
        isDrawn = event

        // The lens's surface, in finer triangles: the model's are too big to bend a picture smoothly.
        let toRoot = lens.transformMatrix(relativeTo: root)
        var surface = Surface()
        for part in model.mesh.contents.models.flatMap(\.parts) {
            guard let triangles = part.triangleIndices else { continue }
            surface.add(part.positions.elements.map {
                let place = toRoot * SIMD4($0, 1)
                return [place.x, place.y, place.z]
            }, triangles: triangles.elements)
        }
        surface.subdivide()
        let indices = surface.triangles
        vertices = surface.points.map { Vertex(position: $0) }
        guard let first = surface.points.first else { throw WatchSceneError.missingPart(lens.name) }
        let low = surface.points.reduce(first, simd_min), high = surface.points.reduce(first, simd_max)
        centre = [(low.x + high.x) / 2, (low.y + high.y) / 2, 0]
        reach = [(high.x - low.x) / 2, (high.y - low.y) / 2]
        radius = reach.max() * 1.5

        var layout = LowLevelMesh.Descriptor()
        layout.vertexCapacity = vertices.count
        layout.indexCapacity = indices.count
        layout.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
            .init(semantic: .uv0, format: .float2, offset: MemoryLayout<Vertex>.offset(of: \.place)!),
        ]
        layout.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        mesh = try LowLevelMesh(descriptor: layout)
        mesh.withUnsafeMutableIndices { buffer in indices.withUnsafeBytes { buffer.copyMemory(from: $0) } }
        mesh.parts.replaceAll([.init(indexCount: indices.count, topology: .triangle,
                                     bounds: BoundingBox(min: low, max: high))])

        canvases = try (0..<2).map { _ in
            let texture = try LowLevelTexture(descriptor: .init(
                pixelFormat: .bgra8Unorm_srgb, width: Self.resolution, height: Self.resolution,
                textureUsage: [.renderTarget, .shaderRead]
            ))
            // The picture has been lit and developed already.
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.color = .init(texture: .init(try TextureResource(from: texture)))
            material.faceCulling = .back
            return Canvas(texture: texture, material: material)
        }
        picture.name = "Magnifier_Picture"
        picture.components.set(ModelComponent(mesh: try MeshResource(from: mesh), materials: [canvases[0].material]))
        picture.position.z = Self.height
        root.addChild(picture)

        renderer = try RealityRenderer()
        renderer.cameraSettings.colorBackground = .color(CGColor(gray: 0, alpha: 1))
        renderer.cameraSettings.antialiasing = .multisample4X
        lights.components.set(light)
        for name in Self.handNames {
            let original = try part(name)
            let copy = original.clone(recursive: true)
            let holder = Entity()
            if let parent = original.parent { holder.setTransformMatrix(parent.transformMatrix(relativeTo: root), relativeTo: nil) }
            holder.addChild(copy)
            hands.append(Hand(original: original, copy: copy))
            parts.append(holder)
        }
        parts += surroundings
        renderer.entities.append(contentsOf: parts + [lights, camera])
        renderer.activeCamera = camera
    }

    private func fade() {
        opacity = max(0, 1 - lift / 0.004) * max(0, 1 - clearness / 0.15)
        picture.isEnabled = opacity > 0
        if opacity < 1 {
            picture.components.set(OpacityComponent(opacity: Float(opacity)))
        } else {
            picture.components.remove(OpacityComponent.self)
        }
    }

    // MARK: - Every frame

    /// Brings the lens up to date. Call just before drawing the watch.
    /// - Returns: what that drawing must wait for.
    func update(_ look: Look) throws -> [RealityRenderer.MetalEventAction] {
        // From behind, nobody sees it.
        guard opacity > 0, look.eye.z > 0 else { return [] }
        let hasMoved = drawn.map { turned(from: $0.eye, to: look.eye) > 0.6 || simd_dot($0.up, look.up) < 0.9999 } ?? true
        let isDrawing = hasMoved || looksDifferent(look)
        if hasMoved { aim(look) }
        // The glass bends a still picture differently as the camera drifts past.
        if hasMoved || tracedEye.map({ turned(from: $0, to: look.eye) > 0.02 }) ?? true {
            tracedEye = look.eye
            trace(from: look.eye)
        }
        guard isDrawing else { return [] }

        for index in hands.indices {
            hands[index].copy.orientation = hands[index].original.orientation
            hands[index].drawnAngle = hands[index].angle
        }
        lights.components[ImageBasedLightComponent.self]?.intensityExponent = look.light
        lights.orientation = simd_quatf(angle: Float(look.lightAngle * .pi / 180), axis: [0, 1, 0])
        // The camera stays where it is until it has to move.
        var look = look
        if !hasMoved, let drawn { (look.eye, look.up) = (drawn.eye, drawn.up) }
        // If this fails, the next frame starts afresh.
        drawn = nil
        drawings += 1
        try renderer.updateAndRender(
            deltaTime: 0, cameraOutput: .init(.singleProjection(colorTexture: canvases[1].texture.read())),
            actionsAfterRender: [.signal(isDrawn, value: drawings)]
        )
        canvases.swapAt(0, 1)
        picture.components[ModelComponent.self]?.materials = [canvases[0].material]
        drawn = look
        return [.wait(for: isDrawn, value: drawings)]
    }

    private func looksDifferent(_ look: Look) -> Bool {
        guard let drawn else { return true }
        // Below this the picture is black anyway.
        let dark: Float = -12
        return abs(max(drawn.light, dark) - max(look.light, dark)) > 0.02
            || abs(drawn.lightAngle - look.lightAngle) > 0.5
            || drawn.lume != look.lume || abs(drawn.date - look.date) > 0.002
            || hands.contains { hand in
                // The seconds hand turns 0.1° in a frame, less than shows, so this draws it in every other one.
                hand.original.name != "DateWheel" && abs((hand.angle - hand.drawnAngle).remainder(dividingBy: 360)) > 0.15
                    && (isUnderLens(hand.angle) || isUnderLens(hand.drawnAngle))
            }
    }

    private func isUnderLens(_ angle: Float) -> Bool {
        abs((angle - 90).remainder(dividingBy: 360)) < 38
    }

    /// How far round the lens the camera has gone, in degrees; coming closer counts too.
    private func turned(from a: SIMD3<Float>, to b: SIMD3<Float>) -> Float {
        simd_distance(a - centre, b - centre) / simd_length(b - centre) * 180 / .pi
    }

    private func aim(_ look: Look) {
        let distance = simd_distance(look.eye, centre)
        camera.components.set(PerspectiveCameraComponent(
            near: max(0.005, distance - 0.03), far: distance + 0.03,
            fieldOfViewInDegrees: atan(radius / distance) * 2 * 180 / .pi
        ))
        camera.look(at: centre, from: look.eye, upVector: look.up, relativeTo: nil)
    }

    /// Finds what each point of the lens shows.
    private func trace(from eye: SIMD3<Float>) {
        let toCamera = camera.orientation.inverse
        let pictureEye = camera.position
        let size = simd_distance(pictureEye, centre) / radius
        for index in vertices.indices {
            let surface = vertices[index].position
            let offset = SIMD2(surface.x - centre.x, surface.y - centre.y)
            let ray = surface - eye
            let slide = SIMD2(ray.x, ray.y) * ((Self.date - surface.z) / min(ray.z, -0.001))
            // Nothing is bent at the rim, so that a hand passing under it isn't broken in two.
            let rim = min(1, simd_length_squared(offset / reach))
            let place = offset * simd_mix(1 / Self.magnification, 1, rim) + slide * simd_mix(Self.slide, 1, rim)
            let point: SIMD3<Float> = [centre.x + place.x, centre.y + place.y, Self.date]
            let seen = toCamera.act(point - pictureEye)
            let scale = size / -seen.z
            vertices[index].place = simd_clamp([0.5 + seen.x * scale / 2, 0.5 + seen.y * scale / 2], [0, 0], [1, 1])
        }
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { buffer in
            vertices.withUnsafeBytes { buffer.copyMemory(from: $0) }
        }
    }
}

/// Triangles that share their corners.
private struct Surface {
    var points: [SIMD3<Float>] = []
    var triangles: [UInt32] = []

    mutating func add(_ points: [SIMD3<Float>], triangles: [UInt32]) {
        let first = UInt32(self.points.count)
        self.points += points
        self.triangles += triangles.map { $0 + first }
    }

    /// Splits every triangle into four.
    mutating func subdivide() {
        var middles: [SIMD2<UInt32>: UInt32] = [:]
        func middle(_ a: UInt32, _ b: UInt32) -> UInt32 {
            let edge = SIMD2(min(a, b), max(a, b))
            if let known = middles[edge] { return known }
            points.append((points[Int(a)] + points[Int(b)]) / 2)
            middles[edge] = UInt32(points.count - 1)
            return UInt32(points.count - 1)
        }
        var finer: [UInt32] = []
        finer.reserveCapacity(triangles.count * 4)
        for start in stride(from: 0, to: triangles.count - 2, by: 3) {
            let (a, b, c) = (triangles[start], triangles[start + 1], triangles[start + 2])
            let (ab, bc, ca) = (middle(a, b), middle(b, c), middle(c, a))
            finer += [a, ab, ca, ab, b, bc, ca, bc, c, ab, bc, ca]
        }
        triangles = finer
    }
}
