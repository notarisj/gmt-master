import Foundation
import RealityKit
import simd

/// The metal parts and the markers with rounded, smooth edges, to put in place of the model's own. A watch can have two sets,
/// the finer one for the High detail setting. Tools/make-detailed-parts.swift makes them.
struct WatchParts: Sendable {
    private struct Part: Sendable {
        var name: String
        var points: [SIMD3<Float>]
        var normals: [SIMD3<Float>]
        var triangles: [UInt32]
    }

    private let parts: [Part]

    /// - Parameter file: as Tools/make-detailed-parts.swift writes it.
    init(_ file: Data) throws {
        var reader = Reader(bytes: file)
        parts = try (0..<reader.number()).map { _ in
            let name = String(decoding: try reader.take(reader.number()), as: UTF8.self)
            let points = try reader.number(), triangles = try reader.number()
            let box = try (0..<4).map { _ in Float(bitPattern: UInt32(try reader.number())) }
            let places = try (0..<3).map { _ in try reader.values(points) }
            let directions = try (0..<3).map { _ in try reader.values(points) }
            let corners = try reader.values(3 * triangles)
            guard corners.allSatisfy({ (0..<Int32(points)).contains($0) }) else { throw CocoaError(.fileReadCorruptFile) }
            return Part(
                name: name,
                points: (0..<points).map { i in
                    SIMD3(Float(places[0][i]), Float(places[1][i]), Float(places[2][i])) / 32_767 * box[3] + [box[0], box[1], box[2]]
                },
                normals: (0..<points).map { i in
                    simd_normalize(SIMD3(Float(directions[0][i]), Float(directions[1][i]), Float(directions[2][i])))
                },
                triangles: corners.map { UInt32($0) }
            )
        }
    }

    /// What the parts of a movement are made of: their names have the finish after a bar, as in "Barrel|Brass".
    @MainActor
    var byName: [(name: String, pieces: [(finish: String, shape: MeshDescriptor)])] {
        let named = parts.map { part in (names: part.name.split(separator: "|").map(String.init), part: part) }
        return Dictionary(grouping: named) { $0.names.first ?? "" }.sorted { $0.key < $1.key }.map { name, pieces in
            (name, pieces.enumerated().map { index, piece in
                var shape = MeshDescriptor(name: piece.part.name)
                shape.positions = .init(piece.part.points)
                shape.normals = .init(piece.part.normals)
                shape.primitives = .triangles(piece.part.triangles)
                shape.materials = .allFaces(UInt32(index))
                return (piece.names.last ?? "", shape)
            })
        }
    }

    /// Puts them in place of the model's own.
    @MainActor
    func apply(to watch: Entity) throws {
        // Their places are as in the model's file, where the watch lies on its back.
        guard let model = watch.findEntity(named: "Watch") else { throw WatchSceneError.missingPart("Watch") }
        for part in parts {
            guard let entity = model.findEntity(named: part.name), var shape = entity.components[ModelComponent.self] else {
                throw WatchSceneError.missingPart(part.name)
            }
            let toPart = entity.transformMatrix(relativeTo: model).inverse
            var descriptor = MeshDescriptor(name: part.name)
            descriptor.positions = .init(part.points.map {
                let place = toPart * SIMD4($0, 1)
                return [place.x, place.y, place.z]
            })
            descriptor.normals = .init(part.normals.map {
                let direction = toPart * SIMD4($0, 0)
                return simd_normalize([direction.x, direction.y, direction.z])
            })
            descriptor.primitives = .triangles(part.triangles)
            shape.mesh = try MeshResource.generate(from: [descriptor])
            entity.components.set(shape)
        }
    }

    private struct Reader {
        let bytes: Data
        private var place = 0

        init(bytes: Data) { self.bytes = bytes }

        mutating func take(_ count: Int) throws -> Data {
            guard count >= 0, count <= bytes.count - place else { throw CocoaError(.fileReadCorruptFile) }
            defer { place += count }
            return bytes[bytes.startIndex + place..<bytes.startIndex + place + count]
        }

        mutating func number() throws -> Int {
            Int(try take(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        }

        /// Differences between neighbours, all their lowest bytes first.
        mutating func values(_ count: Int) throws -> [Int32] {
            guard count <= bytes.count / 3 else { throw CocoaError(.fileReadCorruptFile) }
            return try take(3 * count).withUnsafeBytes { planes in
                var last: Int32 = 0
                return (0..<count).map { i in
                    let step = Int32(planes[i]) | Int32(planes[count + i]) << 8 | Int32(Int8(bitPattern: planes[2 * count + i])) << 16
                    last &+= step
                    return last
                }
            }
        }
    }
}
