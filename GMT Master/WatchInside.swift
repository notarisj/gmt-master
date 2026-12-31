import Foundation
import RealityKit
import simd

/// The parts of a movement and how they turn, from a file of Tools/make-detailed-parts.swift.
struct MovementParts: Sendable {
    let motion: MovementMotion
    let parts: WatchParts

    init(_ file: Data) throws {
        guard file.count > 4 else { throw CocoaError(.fileReadCorruptFile) }
        let size = Int(file.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        guard size < file.count - 4 else { throw CocoaError(.fileReadCorruptFile) }
        let start = file.startIndex + 4
        motion = try MovementMotion(json: file[start..<start + size])
        parts = try WatchParts(Data(file[(start + size)...]))
    }
}

/// A watch with its movement in it: turns the wheels, bends the springs, takes the bracelet off and the layers apart.
@MainActor
final class WatchInside {
    /// How much of it there is to see.
    struct Look {
        var pose: Mechanism.Pose
        /// How far it's apart, 1 being the usual.
        var spreading: Double
        /// How much of the bracelet is there, 0 to 1.
        var bracelet: Double
        /// How far the dial and the plate behind it can be seen through, 0 to 1.
        var clearness = 0.0
    }

    /// Something that moves as a whole.
    private struct Part {
        let entity: Entity
        let name: String
        let rest: SIMD3<Float>
        /// Whether something else turns it, as `WatchScene` does the hands.
        let isTurned: Bool
        let isOfMovement: Bool
        var shown = Transform.identity
    }

    private struct Spring {
        let entity: Entity
        let mesh: LowLevelMesh
        let triangles: [UInt32]
        var shape: SpiralSpring
        var vertices: [Vertex]
    }

    private struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    let mechanism: Mechanism
    private var parts: [Part] = []
    private let bracelet: Entity
    private let solidBack: Entity
    /// What hides the movement from the front and can be made clear. The print, the markers, the ring round the dial and the days
    /// stay, to read the time and the date by.
    private let front: [Entity]
    private var clearness = 0.0
    private var hairspring: Spring
    private var mainspring: Spring
    private var isOpen = true
    /// The triangles of what someone has pointed at, or near.
    private var shapes: [ObjectIdentifier: Shape] = [:]
    private var isPrepared = false

    /// What the still meshes of the watch belong to. The rest is the case.
    private static let layers: [String: [String]] = [
        "Glass": ["Crystal_Glass_Mesh", "Crystal_Cyclops_Mesh"],
        "Gaskets": ["Crystal_Gaskets_Mesh"],
        "Posts": ["HandPosts_Mesh"],
        "Dial": ["Dial_Base_Mesh", "Dial_HourTicks_Mesh", "Dial_Print_Mesh", "Marker_Frames_Mesh", "Marker_Lumes_Mesh", "Rehaut_Mesh"],
        "Crown": ["Crown_Mesh"],
        bracelet: ["Bracelet_Links_Polished_Mesh", "Bracelet_Links_Brushed_Mesh", "Clasp_Polished_Mesh", "Clasp_Brushed_Mesh",
                   "Case_SpringBars_Mesh"],
        solidBack: ["Case_Back_Mesh"],
    ]
    private static let bracelet = "Bracelet"
    private static let solidBack = "SolidBack"
    private static let turned = ["HourHand", "MinuteHand", "SecondHand", "GmtHand", "Bezel", "DateWheel"]
    private static let springs = ["Hairspring", "Mainspring"]

    // MARK: - Putting it together

    /// Puts the movement into the model, and what comes apart into entities of its own.
    /// - Parameter kept: names of meshes that mustn't be joined with others.
    static func prepare(_ watch: Entity, with movement: MovementParts, kept: Set<String>) throws {
        // Their places are as in the model's file.
        guard let model = watch.findEntity(named: "Watch") else { throw WatchSceneError.missingPart("Watch") }
        var stillMeshes: [Entity] = []
        func collect(_ entity: Entity) {
            guard !turned.contains(entity.name) else { return }
            if entity.components.has(ModelComponent.self) { stillMeshes.append(entity) }
            for child in entity.children { collect(child) }
        }
        collect(model)
        for name in Array(layers.keys) + ["Case"] {
            let layer = Entity()
            layer.name = "Layer_\(name)"
            model.addChild(layer)
            for mesh in stillMeshes where layers.first(where: { $0.value.contains(mesh.name) })?.key ?? "Case" == name {
                layer.addChild(mesh, preservingWorldTransform: true)
            }
            try layer.mergeStillMeshes(moving: [], kept: kept)
        }
        for (name, pieces) in movement.parts.byName {
            let part = Entity()
            part.components.set(ModelComponent(mesh: try MeshResource.generate(from: pieces.map(\.shape)),
                                               materials: try pieces.map { piece in
                guard let finish = Finish.named(piece.finish) else { throw WatchSceneError.missingPart(piece.finish) }
                return finish
            }))
            // The date's ring has its teeth from the movement, and turns with them.
            if name == "DateWheel" {
                guard let ring = model.findEntity(named: name) else { throw WatchSceneError.missingPart(name) }
                part.name = "DateWheel_Teeth"
                model.addChild(part)
                ring.addChild(part, preservingWorldTransform: true)
            } else {
                part.name = "Movement_\(name)"
                model.addChild(part)
            }
        }
    }

    /// - Parameter watch: a copy of what `prepare` was given.
    init(_ watch: Entity, motion: MovementMotion) throws {
        func part(_ name: String) throws -> Entity {
            guard let entity = watch.findEntity(named: name) else { throw WatchSceneError.missingPart(name) }
            return entity
        }
        mechanism = Mechanism(motion)
        bracelet = try part("Layer_\(Self.bracelet)")
        solidBack = try part("Layer_\(Self.solidBack)")
        front = try ["Dial_Base_Mesh", "DateWheel_Mesh", "DateWheel_Teeth", "Movement_MainPlate"].map(part)
        for name in Self.turned {
            let entity = try part(name)
            parts.append(Part(entity: entity, name: name, rest: entity.position, isTurned: true, isOfMovement: false))
        }
        for name in ["Glass", "Gaskets", "Posts", "Dial", "Case", "Crown"] {
            parts.append(Part(entity: try part("Layer_\(name)"), name: name, rest: .zero, isTurned: false, isOfMovement: false))
        }
        let prefix = "Movement_"
        for entity in try part("Watch").children where entity.name.hasPrefix(prefix) {
            parts.append(Part(entity: entity, name: String(entity.name.dropFirst(prefix.count)), rest: .zero, isTurned: false,
                              isOfMovement: true))
        }
        hairspring = try Self.spring(motion.springs.hairspring, of: part("Movement_Hairspring"), axis: motion.axes["Hairspring"])
        mainspring = try Self.spring(motion.springs.mainspring, of: part("Movement_Mainspring"), axis: motion.axes["Barrel"])
        show(nil)
    }

    /// Gives a spring a mesh whose points can be moved.
    private static func spring(_ spring: MovementMotion.Spring, of entity: Entity, axis: SIMD2<Double>?) throws -> Spring {
        guard var model = entity.components[ModelComponent.self], let axis,
              let part = model.mesh.contents.models.flatMap(\.parts).first,
              let normals = part.normals?.elements, let indices = part.triangleIndices?.elements else {
            throw WatchSceneError.missingPart(entity.name)
        }
        let positions = part.positions.elements
        var layout = LowLevelMesh.Descriptor()
        layout.vertexCapacity = positions.count
        layout.indexCapacity = indices.count
        layout.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
            .init(semantic: .normal, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.normal)!),
        ]
        layout.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        let mesh = try LowLevelMesh(descriptor: layout)
        mesh.withUnsafeMutableIndices { buffer in indices.withUnsafeBytes { buffer.copyMemory(from: $0) } }
        // It never leaves its barrel, or the balance's side of the movement.
        var bounds = model.mesh.bounds
        bounds.min -= [0.001, 0, 0.001]
        bounds.max += [0.001, 0, 0.001]
        mesh.parts.replaceAll([.init(indexCount: indices.count, topology: .triangle, bounds: bounds)])
        model.mesh = try MeshResource(from: mesh)
        entity.components.set(model)
        return Spring(entity: entity, mesh: mesh, triangles: indices,
                      shape: SpiralSpring(spring, axis: axis, positions: positions.map { $0 * 1_000 }, normals: normals),
                      vertices: zip(positions, normals).map { Vertex(position: $0, normal: $1) })
    }

    // MARK: - Every frame

    /// - Parameter look: nil shows the watch closed, as if it had no movement.
    func show(_ look: Look?) {
        guard look != nil || isOpen else { return }
        if isOpen != (look != nil) {
            isOpen = look != nil
            for part in parts where part.isOfMovement { part.entity.isEnabled = isOpen }
            // With the movement there's a back that can be seen through.
            solidBack.isEnabled = !isOpen
        }
        for index in parts.indices {
            let part = parts[index]
            var transform = Transform.identity
            if !part.isTurned, let look {
                for step in mechanism.steps(part.name, in: look.pose) { transform.apply(step) }
            }
            transform.translation += part.rest
            if let look { transform.translation.y += Float(look.spreading * Layers.distance(of: part.name) / 1_000) }
            guard transform != part.shown || part.isTurned else { continue }
            parts[index].shown = transform
            if part.isTurned {
                part.entity.position = transform.translation
            } else {
                part.entity.transform = transform
            }
        }
        fade(bracelet, to: look?.bracelet ?? 1)
        let clearness = look?.clearness ?? 0
        if clearness != self.clearness {
            self.clearness = clearness
            for entity in front { fade(entity, to: 1 - 0.94 * clearness) }
        }
        if let look {
            bend(&hairspring, to: look.pose.hairspring)
            bend(&mainspring, to: look.pose.mainspring)
        }
    }

    private func bend(_ spring: inout Spring, to amount: Double) {
        var moved = spring.vertices
        let hasChanged = spring.shape.bend(to: amount) { index, place, normal in
            moved[index].position.x = Float(place.x / 1_000)
            moved[index].position.z = Float(place.y / 1_000)
            moved[index].normal.x = Float(normal.x)
            moved[index].normal.z = Float(normal.y)
        }
        guard hasChanged else { return }
        spring.vertices = moved
        spring.mesh.withUnsafeMutableBytes(bufferIndex: 0) { buffer in
            moved.withUnsafeBytes { buffer.copyMemory(from: $0) }
        }
    }

    private func fade(_ entity: Entity, to opacity: Double) {
        entity.isEnabled = opacity > 0
        if opacity < 1 {
            entity.components.set(OpacityComponent(opacity: Float(opacity)))
        } else {
            entity.components.remove(OpacityComponent.self)
        }
    }
}

// MARK: - What is where

extension WatchInside {
    fileprivate struct Shape {
        var points: [SIMD3<Float>]
        var triangles: [UInt32]
    }

    /// Everything that can be pointed at, by the name of its part.
    private func pieces() -> [(name: String, entity: Entity, model: ModelComponent)] {
        guard isOpen else { return [] }
        var pieces: [(String, Entity, ModelComponent)] = []
        func collect(_ entity: Entity, _ name: String) {
            // The lens moves with the glass, but it's another thing.
            let name = entity.name == "Crystal_Cyclops_Mesh" ? "Lens" : name
            if let model = entity.components[ModelComponent.self] { pieces.append((name, entity, model)) }
            for child in entity.children { collect(child, name) }
        }
        for part in parts { collect(part.entity, part.name) }
        return pieces
    }

    /// Reads the triangles of one more piece: all of them at once would hold up a frame.
    func prepareShape() {
        guard !isPrepared else { return }
        for (_, entity, model) in pieces() where shapes[ObjectIdentifier(entity)] == nil && !isSpring(entity) {
            _ = shape(of: entity, model)
            return
        }
        isPrepared = isOpen
    }

    private func isSpring(_ entity: Entity) -> Bool { entity === hairspring.entity || entity === mainspring.entity }

    /// The part that a ray meets first. What can be seen through only counts if nothing is behind it.
    func part(from eye: SIMD3<Float>, along ray: SIMD3<Float>) -> String? {
        var solid: (name: String, distance: Float)?, clear: (name: String, distance: Float)?
        for (name, entity, model) in pieces() {
            let toPart = entity.transformMatrix(relativeTo: nil).inverse
            let from = toPart * SIMD4(eye, 1), along = toPart * SIMD4(ray, 0)
            let isClear = (model.materials.first as? PhysicallyBasedMaterial)?.writesDepth == false
                || clearness > 0.3 && front.contains { $0 === entity }
            let limit = (isClear ? clear : solid)?.distance ?? .infinity
            guard let distance = distance(to: entity, model, from: [from.x, from.y, from.z], along: [along.x, along.y, along.z],
                                          limit: limit) else { continue }
            if isClear { clear = (name, distance) } else { solid = (name, distance) }
        }
        return (solid ?? clear)?.name
    }

    private func distance(to entity: Entity, _ model: ModelComponent, from eye: SIMD3<Float>, along ray: SIMD3<Float>,
                          limit: Float) -> Float? {
        let box = model.mesh.bounds
        let step = 1 / ray.replacing(with: 1e-12, where: simd_abs(ray) .< 1e-12)
        let a = (box.min - eye) * step, b = (box.max - eye) * step
        guard max(simd_min(a, b).max(), 0) <= min(simd_max(a, b).min(), limit) else { return nil }
        let shape = shape(of: entity, model)
        var nearest = limit
        shape.points.withUnsafeBufferPointer { points in
            for start in stride(from: 0, to: shape.triangles.count - 2, by: 3) {
                let corner = points[Int(shape.triangles[start])]
                let u = points[Int(shape.triangles[start + 1])] - corner, v = points[Int(shape.triangles[start + 2])] - corner
                let p = simd_cross(ray, v), size = simd_dot(u, p)
                guard size != 0 else { continue }
                let away = eye - corner, across = simd_dot(away, p) / size
                guard across >= 0, across <= 1 else { continue }
                let q = simd_cross(away, u), up = simd_dot(ray, q) / size
                guard up >= 0, across + up <= 1 else { continue }
                let distance = simd_dot(v, q) / size
                if distance > 0, distance < nearest { nearest = distance }
            }
        }
        return nearest < limit ? nearest : nil
    }

    private func shape(of entity: Entity, _ model: ModelComponent) -> Shape {
        // The springs' points move.
        for spring in [hairspring, mainspring] where spring.entity === entity {
            return Shape(points: spring.vertices.map(\.position), triangles: spring.triangles)
        }
        if let shape = shapes[ObjectIdentifier(entity)] { return shape }
        var shape = Shape(points: [], triangles: [])
        for part in model.mesh.contents.models.flatMap(\.parts) {
            let first = UInt32(shape.points.count)
            shape.points += part.positions.elements
            shape.triangles += (part.triangleIndices?.elements ?? []).map { $0 + first }
        }
        shapes[ObjectIdentifier(entity)] = shape
        return shape
    }

    /// The meshes of a part.
    func entities(of part: String) -> [Entity] { pieces().filter { $0.name == part }.map(\.entity) }
}

private extension Transform {
    /// Moves on what it has moved so far.
    mutating func apply(_ step: Mechanism.Step) {
        let turn: simd_quatf, centre: SIMD3<Float>
        switch step {
        case .turn(let axis, let degrees):
            // The dial faces the other way along y, so this is clockwise.
            turn = simd_quatf(angle: Float(degrees.remainder(dividingBy: 360) * .pi / 180), axis: [0, 1, 0])
            centre = [Float(axis.x / 1_000), 0, Float(axis.y / 1_000)]
        case .roll(let axis, let degrees):
            turn = simd_quatf(angle: Float(-degrees.remainder(dividingBy: 360) * .pi / 180), axis: [1, 0, 0])
            centre = [0, Float(axis.x / 1_000), Float(axis.y / 1_000)]
        case .slide(let distance):
            translation.x += Float(distance / 1_000)
            return
        }
        rotation = turn * rotation
        translation = turn.act(translation - centre) + centre
    }
}
