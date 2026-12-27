import RealityKit
import simd

extension Entity {
    /// Joins the meshes under this entity that share a material, except inside `moving` parts and those `kept`, by name.
    /// Every mesh costs the processor time in every frame, however simple it is.
    @MainActor
    func mergeStillMeshes(moving: Set<String>, kept: Set<String>) throws {
        var groups: [String: (material: any Material, sources: [Entity], parts: [MergedPart])] = [:]

        func collect(_ entity: Entity) {
            guard !moving.contains(entity.name) else { return }
            if let model = entity.components[ModelComponent.self], model.materials.count == 1,
               let material = model.materials.first as? PhysicallyBasedMaterial, let name = material.name, !kept.contains(entity.name) {
                let transform = entity.transformMatrix(relativeTo: self)
                let parts = model.mesh.contents.models.flatMap(\.parts).compactMap { MergedPart($0, transform: transform) }
                if !parts.isEmpty, model.mesh.contents.instances.count <= 1 {
                    groups[name, default: (material, [], [])].sources.append(entity)
                    groups[name]?.parts += parts
                }
            }
            for child in entity.children { collect(child) }
        }
        collect(self)

        for (name, group) in groups where group.sources.count > 1 {
            var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], indices: [UInt32] = []
            for part in group.parts {
                let first = UInt32(positions.count)
                positions += part.positions
                normals += part.normals
                indices += part.indices.map { $0 + first }
            }
            var descriptor = MeshDescriptor(name: name)
            descriptor.positions = .init(positions)
            descriptor.normals = .init(normals)
            descriptor.primitives = .triangles(indices)
            let merged = Entity()
            merged.name = "Merged_\(name)"
            merged.components.set(ModelComponent(mesh: try MeshResource.generate(from: [descriptor]), materials: [group.material]))
            addChild(merged)
            for source in group.sources { source.components.remove(ModelComponent.self) }
        }
    }
}

private struct MergedPart {
    var positions: [SIMD3<Float>]
    var normals: [SIMD3<Float>]
    var indices: [UInt32]

    init?(_ part: MeshResource.Part, transform: simd_float4x4) {
        guard let triangles = part.triangleIndices, let normals = part.normals else { return nil }
        positions = part.positions.elements.map {
            let place = transform * SIMD4($0, 1)
            return [place.x, place.y, place.z]
        }
        self.normals = normals.elements.map {
            let direction = transform * SIMD4($0, 0)
            return simd_normalize([direction.x, direction.y, direction.z])
        }
        indices = triangles.elements
    }
}
