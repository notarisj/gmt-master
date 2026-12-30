#!/usr/bin/env swift
// Makes the finer parts for the High detail setting. They have the same places as in the model, so they only have to be
// put in instead.
//
// Usage: swiftc -O Tools/make-detailed-parts.swift -o <somewhere> && <somewhere> <file> [model .rkassets [movement.json]]
// Tools/seal-model.swift runs it by itself for a finer version called watch-detail.usdz, and for the movement.
//
// With a .usdz, the same watch with more triangles: takes the meshes that have the same names as the model's, as they
// are. docs/MODEL.md says what it has to be like.
// With a movement.json too, the .usdz is the same watch with its movement inside: takes what the model doesn't have, and the
// back it can be seen through. docs/MODEL.md says what that has to be like.
// With the high-poly .FBX the present model was bought with: takes the metal parts and the markers, where their edges are
// rounded and smooth, and makes them lighter. The model itself, with everything that was changed in it since, stays as it
// is.
//
// Reads   that file, and the model: Model/Rolex.rkassets unless another is named
// Writes  detail.bin beside the model, for the High detail setting
//         movement.bin, or movement-detail.bin, instead, for the movement
//         parts.bin, only from the .FBX: smoother parts for every day, with about as many triangles as the model's
//         for Tools/seal-model.swift and Tools/pack-web-model.swift. Keep them out of any public repository.
//
// The bought parts have many times the triangles they need, as every surface is divided as finely as its sharpest edge.
// This takes out those that change the shape and what is mirrored in it the least.
import CryptoKit
import Foundation
import ModelIO
import simd

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("error: \(reason)\n".utf8))
    exit(1)
}

/// The parts of the model, and what each is made of in the bought file.
let sources: [(part: String, pieces: [String])] = [
    ("Bezel_Ring_Mesh", ["2.002"]),
    ("Crown_Mesh", ["2.006"]),
    ("Bracelet_Links_Brushed_Mesh", ["2.007", "2.009", "2.014", "2.015", "2.016"]),
    ("Bracelet_Links_Polished_Mesh", ["2.008", "2.010", "2.011", "2.012", "2.013"]),
    ("Clasp_Brushed_Mesh", ["2.023", "2.024", "2.025", "2.027", "2.030", "2.031"]),
    ("Clasp_Polished_Mesh", ["0.025", "2.018", "2.022", "2.026", "2.028", "2.029", "2.032", "2.033", "2.034"]),
    ("Marker_Frames_Mesh", (2...12).map { String(format: "3.%03d", $0) }),
    ("Marker_Lumes_Mesh", (13...23).map { String(format: "3.%03d", $0) }),
]
/// The two sets, and how far a surface may move in each, in mm. The finer one can't be told from the bought parts, however
/// close. The other one leaves the bracelet as it is: with so few triangles, its broad surfaces would mirror unevenly.
let versions = [
    (file: "parts", tolerance: 0.006, leavesOut: ["Bracelet", "Clasp"]),
    (file: "detail", tolerance: 0.0015, leavesOut: []),
]
/// What is further than this from the model's own part, in mm, was taken out of it, as it's hidden inside the watch.
let reach = 0.4
/// How many mm a whole turn of a normal by one radian counts for. Polished steel shows a wrong direction long before a
/// wrong place.
let normalWeight = 0.12

// MARK: - The FBX file

final class Node {
    var name = "", values: [Any] = [], children: [Node] = []
    subscript(_ name: String) -> Node? { children.first { $0.name == name } }
    func all(_ name: String) -> [Node] { children.filter { $0.name == name } }
}

struct Reader {
    let bytes: Data

    func number<T>(_ type: T.Type, at place: Int) -> T {
        bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: place, as: type) }
    }

    func list<T>(_ type: T.Type, at place: inout Int) -> [T] {
        let count = Int(number(UInt32.self, at: place)), isPacked = number(UInt32.self, at: place + 4) == 1
        let length = Int(number(UInt32.self, at: place + 8)), size = count * MemoryLayout<T>.stride
        var data = bytes.subdata(in: place + 12..<place + 12 + length)
        place += 12 + length
        // Without the two bytes zlib puts in front.
        if isPacked { data = (try? (data.dropFirst(2) as NSData).decompressed(using: .zlib) as Data) ?? Data() }
        guard data.count == size else { fail("The file is damaged") }
        return data.withUnsafeBytes { Array($0.bindMemory(to: T.self)) }
    }

    func node(at place: inout Int) -> Node? {
        let end = Int(number(UInt64.self, at: place)), count = Int(number(UInt64.self, at: place + 8))
        let nameLength = Int(bytes[place + 24])
        place += 25
        guard end > 0 else { return nil }
        let node = Node()
        node.name = String(decoding: bytes[place..<place + nameLength], as: UTF8.self)
        place += nameLength
        for _ in 0..<count {
            let kind = UnicodeScalar(bytes[place])
            place += 1
            switch kind {
            case "Y": node.values.append(number(Int16.self, at: place)); place += 2
            case "C": node.values.append(bytes[place]); place += 1
            case "I": node.values.append(number(Int32.self, at: place)); place += 4
            case "F": node.values.append(number(Float.self, at: place)); place += 4
            case "D": node.values.append(number(Double.self, at: place)); place += 8
            case "L": node.values.append(number(Int64.self, at: place)); place += 8
            case "d": node.values.append(list(Double.self, at: &place))
            case "f": node.values.append(list(Float.self, at: &place))
            case "i": node.values.append(list(Int32.self, at: &place))
            case "l": node.values.append(list(Int64.self, at: &place))
            case "b", "c": node.values.append(list(UInt8.self, at: &place))
            case "S", "R":
                let length = Int(number(UInt32.self, at: place))
                node.values.append(String(decoding: bytes[place + 4..<place + 4 + length], as: UTF8.self))
                place += 4 + length
            default: fail("The file has something unknown in it")
            }
        }
        while place < end, let child = self.node(at: &place) { node.children.append(child) }
        place = end
        return node
    }
}

struct Mesh {
    var points: [SIMD3<Double>] = []
    var normals: [SIMD3<Double>] = []
    var triangles: [SIMD3<Int32>] = []
}

/// Each piece by its name, in mm.
func pieces(in url: URL) throws -> [String: Mesh] {
    let reader = Reader(bytes: try Data(contentsOf: url))
    guard reader.bytes.prefix(18) == Data("Kaydara FBX Binary".utf8), reader.number(UInt32.self, at: 23) >= 7500 else {
        fail("That isn't an FBX file of a kind that can be read here")
    }
    var top: [String: Node] = [:], place = 27
    while let node = reader.node(at: &place) { top[node.name] = node }
    guard let objects = top["Objects"], let connections = top["Connections"] else { fail("The file has no parts") }
    var geometries: [Int64: Node] = [:], names: [Int64: String] = [:]
    for node in objects.all("Geometry") { geometries[node.values[0] as! Int64] = node }
    for node in objects.all("Model") {
        names[node.values[0] as! Int64] = String((node.values[1] as! String).prefix { $0 != "\0" }.replacing("SUBD ", with: ""))
    }
    var found: [String: Mesh] = [:]
    for link in connections.children where link.values.first as? String == "OO" {
        guard let geometry = geometries[link.values[1] as! Int64], let name = names[link.values[2] as! Int64],
              let points = geometry["Vertices"]?.values[0] as? [Double],
              let corners = geometry["PolygonVertexIndex"]?.values[0] as? [Int32],
              let layer = geometry["LayerElementNormal"], let normals = layer["Normals"]?.values[0] as? [Double] else { continue }
        let normalPlaces = layer["NormalsIndex"]?.values[0] as? [Int32]
        // The same point with the same normal is one vertex.
        var mesh = Mesh(), vertices: [SIMD4<Int32>: Int32] = [:], polygon: [Int32] = []
        for (number, corner) in corners.enumerated() {
            let isLast = corner < 0, point = Int(isLast ? ~corner : corner)
            let place = normalPlaces.map { Int($0[number]) } ?? number
            let normal = simd_normalize(SIMD3(normals[3 * place], normals[3 * place + 1], normals[3 * place + 2]))
            let rounded = SIMD3<Int32>((normal * 2_000).rounded(.toNearestOrEven))
            let id = SIMD4(Int32(point), rounded.x, rounded.y, rounded.z)
            if vertices[id] == nil {
                vertices[id] = Int32(mesh.points.count)
                mesh.points.append([points[3 * point], points[3 * point + 1], points[3 * point + 2]])
                mesh.normals.append(normal)
            }
            polygon.append(vertices[id]!)
            guard isLast else { continue }
            for next in 1..<polygon.count - 1 { mesh.triangles.append([polygon[0], polygon[next], polygon[next + 1]]) }
            polygon = []
        }
        found[name] = mesh
    }
    return found
}

// MARK: - Only what the model has

/// The surface of one of the model's own parts.
struct Surface {
    private typealias Cell = SIMD3<Int32>
    private var corners: [SIMD3<Double>] = []
    private var cells: [Cell: [Int]] = [:]

    init(_ mesh: MDLMesh) {
        let toRoot = MDLTransform.globalTransform(with: mesh, atTime: 0)
        guard let places = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) else { return }
        for case let part as MDLSubmesh in mesh.submeshes ?? [] {
            let indices = part.indexBuffer(asIndexType: .uInt32).map().bytes.bindMemory(to: UInt32.self, capacity: part.indexCount)
            for i in 0..<part.indexCount {
                let p = (places.dataStart + Int(indices[i]) * places.stride).loadUnaligned(as: (Float, Float, Float).self)
                let place = toRoot * SIMD4(p.0, p.1, p.2, 1) * 1_000
                corners.append([Double(place.x), Double(place.y), Double(place.z)])
            }
        }
        for i in stride(from: 0, to: corners.count, by: 3) {
            let low = Self.cell(simd_min(corners[i], simd_min(corners[i + 1], corners[i + 2])) - reach)
            let high = Self.cell(simd_max(corners[i], simd_max(corners[i + 1], corners[i + 2])) + reach)
            for x in low.x...high.x { for y in low.y...high.y { for z in low.z...high.z { cells[[x, y, z], default: []].append(i) } } }
        }
    }

    private static func cell(_ point: SIMD3<Double>) -> Cell { Cell((point / 0.5).rounded(.down)) }

    func isNear(_ p: SIMD3<Double>) -> Bool {
        (cells[Self.cell(p)] ?? []).contains { i in
            let a = corners[i], b = corners[i + 1], c = corners[i + 2]
            let across = simd_cross(b - a, c - a), size = simd_length_squared(across)
            if size > 0 {
                let u = simd_dot(simd_cross(b - a, p - a), across) / size, v = simd_dot(simd_cross(p - a, c - a), across) / size
                if u >= 0, v >= 0, u + v <= 1 { return abs(simd_dot(p - a, across)) / size.squareRoot() < reach }
            }
            return [(a, b), (b, c), (c, a)].contains { from, to in
                let along = to - from
                let t = min(max(simd_dot(p - from, along) / max(simd_length_squared(along), 1e-18), 0), 1)
                return simd_distance(p, from + along * t) < reach
            }
        }
    }
}

extension Mesh {
    /// Without the triangles that are nowhere near the surface.
    func trimmed(to surface: Surface) -> Mesh {
        let isNear = points.map(surface.isNear)
        var trimmed = self
        trimmed.triangles = triangles.filter { t in (0..<3).contains { isNear[Int(t[$0])] } }
        return trimmed
    }
}

// MARK: - Fewer triangles

/// How far, squared, a point and its normal are from the surfaces it stands for (Garland and Heckbert, 1998).
struct Quadric {
    typealias Vector = SIMD8<Double>
    private var rows = [Vector](repeating: .zero, count: 6)
    private var linear = Vector.zero
    private var constant = 0.0
    private(set) var area = 0.0

    mutating func add(_ p: Vector, _ q: Vector, _ r: Vector, area: Double) {
        func dot(_ a: Vector, _ b: Vector) -> Double { (a * b).sum() }
        var first = q - p
        first /= max(dot(first, first).squareRoot(), 1e-12)
        var second = r - p
        second -= first * dot(first, second)
        second /= max(dot(second, second).squareRoot(), 1e-12)
        for i in 0..<6 {
            var row = -(first * first[i]) - second * second[i]
            row[i] += 1
            rows[i] += row * area
        }
        let along = dot(p, first), across = dot(p, second)
        linear += (first * along + second * across - p) * area
        constant += (dot(p, p) - along * along - across * across) * area
        self.area += area
    }

    static func += (left: inout Quadric, right: Quadric) {
        for i in 0..<6 { left.rows[i] += right.rows[i] }
        left.linear += right.linear
        left.constant += right.constant
        left.area += right.area
    }

    func error(at v: Vector) -> Double {
        var sum = constant + 2 * (linear * v).sum()
        for i in 0..<6 { sum += v[i] * (rows[i] * v).sum() }
        return max(0, sum) / max(area, 1e-12)
    }
}

struct Step {
    var error: Double
    var from: Int32
    var to: Int32
    var age: Int32
}

/// The cheapest step first.
struct Heap {
    private(set) var steps: [Step] = []

    mutating func push(_ step: Step) {
        steps.append(step)
        var child = steps.count - 1
        while child > 0, case let parent = (child - 1) / 2, steps[child].error < steps[parent].error {
            steps.swapAt(child, parent)
            child = parent
        }
    }

    mutating func pop() -> Step? {
        guard let first = steps.first else { return nil }
        let last = steps.removeLast()
        guard !steps.isEmpty else { return first }
        steps[0] = last
        var parent = 0
        while true {
            var least = parent
            for child in [2 * parent + 1, 2 * parent + 2] where child < steps.count && steps[child].error < steps[least].error {
                least = child
            }
            guard least != parent else { return first }
            steps.swapAt(parent, least)
            parent = least
        }
    }
}

/// Lets points slide onto a neighbour, the least noticeable first, for as long as that stays within the tolerance.
func simplified(_ mesh: Mesh, tolerance: Double) -> Mesh {
    let count = mesh.points.count
    var triangles = mesh.triangles, isGone = [Bool](repeating: false, count: triangles.count)
    var around = [[Int32]](repeating: [], count: count)
    for (number, triangle) in triangles.enumerated() { for i in 0..<3 { around[Int(triangle[i])].append(Int32(number)) } }

    // Where surfaces end, or meet at a sharp edge, every point stays.
    var isFixed = [Bool](repeating: false, count: count)
    struct Edge: Hashable { let a, b: Int32 }
    var edges: [Edge: Int] = [:]
    for triangle in triangles {
        for i in 0..<3 {
            let (a, b) = (triangle[i], triangle[(i + 1) % 3])
            edges[Edge(a: min(a, b), b: max(a, b)), default: 0] += 1
        }
    }
    for (edge, uses) in edges where uses != 2 { isFixed[Int(edge.a)] = true; isFixed[Int(edge.b)] = true }

    let vectors = (0..<count).map { i -> Quadric.Vector in
        let p = mesh.points[i], n = mesh.normals[i] * normalWeight
        return [p.x, p.y, p.z, n.x, n.y, n.z, 0, 0]
    }
    func crossed(_ t: SIMD3<Int32>) -> SIMD3<Double> {
        simd_cross(mesh.points[Int(t.y)] - mesh.points[Int(t.x)], mesh.points[Int(t.z)] - mesh.points[Int(t.x)])
    }
    var quadrics = [Quadric](repeating: Quadric(), count: count)
    for t in triangles {
        var quadric = Quadric()
        quadric.add(vectors[Int(t.x)], vectors[Int(t.y)], vectors[Int(t.z)], area: simd_length(crossed(t)) / 2)
        for i in 0..<3 { quadrics[Int(t[i])] += quadric }
    }

    var ages = [Int32](repeating: 0, count: count), heap = Heap()
    let limit = tolerance * tolerance
    func neighbours(_ v: Int32) -> Set<Int32> {
        var found = Set<Int32>()
        for t in around[Int(v)] { for i in 0..<3 where triangles[Int(t)][i] != v { found.insert(triangles[Int(t)][i]) } }
        return found
    }
    func propose(_ from: Int32) {
        guard !isFixed[Int(from)] else { return }
        for to in neighbours(from) {
            let error = quadrics[Int(from)].error(at: vectors[Int(to)])
            if error < limit { heap.push(Step(error: error, from: from, to: to, age: ages[Int(from)])) }
        }
    }
    for v in 0..<Int32(count) { propose(v) }

    while let step = heap.pop() {
        let from = Int(step.from), to = Int(step.to)
        guard step.age == ages[from], !around[from].isEmpty, !around[to].isEmpty else { continue }
        // Still next to each other, and with nothing folded over or pinched together.
        guard neighbours(step.from).intersection(neighbours(step.to)).count == 2 else { continue }
        var isShared = false, isFolded = false
        for t in around[from] {
            var triangle = triangles[Int(t)]
            if (0..<3).contains(where: { triangle[$0] == step.to }) { isShared = true; continue }
            let before = crossed(triangle)
            for i in 0..<3 where triangle[i] == step.from { triangle[i] = step.to }
            let after = crossed(triangle)
            if simd_dot(before, after) < 0.8 * simd_length(before) * simd_length(after) || simd_length(after) < 1e-9 {
                isFolded = true
                break
            }
        }
        guard isShared, !isFolded else { continue }
        for t in around[from] {
            if (0..<3).contains(where: { triangles[Int(t)][$0] == step.to }) {
                isGone[Int(t)] = true
                for i in 0..<3 { around[Int(triangles[Int(t)][i])].removeAll { $0 == t && triangles[Int(t)][i] != step.from } }
            } else {
                for i in 0..<3 where triangles[Int(t)][i] == step.from { triangles[Int(t)][i] = step.to }
                around[to].append(t)
            }
        }
        around[from] = []
        quadrics[to] += quadrics[from]
        for v in neighbours(step.to).union([step.to]) {
            ages[Int(v)] += 1
            propose(v)
        }
    }

    var result = Mesh(), places: [Int32: Int32] = [:]
    for (number, triangle) in triangles.enumerated() where !isGone[number] {
        var placed = SIMD3<Int32>()
        for i in 0..<3 {
            if places[triangle[i]] == nil {
                places[triangle[i]] = Int32(result.points.count)
                result.points.append(mesh.points[Int(triangle[i])])
                result.normals.append(mesh.normals[Int(triangle[i])])
            }
            placed[i] = places[triangle[i]]!
        }
        result.triangles.append(placed)
    }
    return result
}

// MARK: - Writing it

/// Differences between neighbours, their lowest bytes first: much easier to compress. WatchParts.swift puts them back.
func planes(_ values: [Int32]) -> Data {
    var last: Int32 = 0
    let steps = values.map { value -> UInt32 in
        defer { last = value }
        return UInt32(bitPattern: value &- last)
    }
    return Data([0, 8, 16].flatMap { shift in steps.map { UInt8(truncatingIfNeeded: $0 >> shift) } })
}

/// Tells the model from any other. Parts made for another one don't fit it, and are left alone.
func mark(of model: URL) throws -> Data {
    let inside = try FileManager.default.contentsOfDirectory(at: model, includingPropertiesForKeys: nil)
    guard let file = inside.first(where: { ["usdz", "usdc", "usd"].contains($0.pathExtension) }) else { fail("There is no model in \(model.path)") }
    return Data(SHA256.hash(data: try Data(contentsOf: file)))
}

extension Mesh {
    /// - Returns: nil if it has several materials, as a part can only have one.
    init?(_ mesh: MDLMesh) {
        guard let parts = mesh.submeshes as? [MDLSubmesh], parts.count == 1, let part = parts.first else { return nil }
        guard let places = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3),
              let directions = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal, as: .float3),
              part.geometryType == .triangles else { fail("\(mesh.name) has no normals, or isn't made of triangles") }
        let toRoot = MDLTransform.globalTransform(with: mesh, atTime: 0)
        for i in 0..<mesh.vertexCount {
            let p = (places.dataStart + i * places.stride).loadUnaligned(as: (Float, Float, Float).self)
            let n = (directions.dataStart + i * directions.stride).loadUnaligned(as: (Float, Float, Float).self)
            let place = toRoot * SIMD4(p.0, p.1, p.2, 1) * 1_000, direction = toRoot * SIMD4(n.0, n.1, n.2, 0)
            points.append([Double(place.x), Double(place.y), Double(place.z)])
            normals.append(simd_normalize([Double(direction.x), Double(direction.y), Double(direction.z)]))
        }
        let indices = part.indexBuffer(asIndexType: .uInt32).map().bytes.bindMemory(to: UInt32.self, capacity: part.indexCount)
        triangles = stride(from: 0, to: part.indexCount, by: 3).map { i in
            SIMD3(Int32(indices[i]), Int32(indices[i + 1]), Int32(indices[i + 2]))
        }
    }

    var bounds: (low: SIMD3<Double>, high: SIMD3<Double>) {
        (points.reduce(points[0], simd_min), points.reduce(points[0], simd_max))
    }
}

func meshes(in file: URL) -> [String: MDLMesh] {
    let asset = MDLAsset(url: file)
    // Keeps the asset for as long as its meshes.
    assets.append(asset)
    return Dictionary((asset.childObjects(of: MDLMesh.self) as? [MDLMesh] ?? []).map { ($0.name, $0) }) { first, _ in first }
}
var assets: [MDLAsset] = []

guard (2...4).contains(CommandLine.arguments.count) else { fail("Say where the finer model is") }
let finer = URL(fileURLWithPath: CommandLine.arguments[1])
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let model = CommandLine.arguments.count >= 3 ? URL(fileURLWithPath: CommandLine.arguments[2]) : root.appending(path: "Model/Rolex.rkassets")
let models = try FileManager.default.contentsOfDirectory(at: model, includingPropertiesForKeys: nil)
guard let modelFile = models.first(where: { ["usdz", "usdc", "usd"].contains($0.pathExtension) }) else { fail("There is no model") }
let own = meshes(in: modelFile), modelMark = try mark(of: model)

/// Every part by name, for WatchParts.swift to read.
/// - Parameter motion: how they move, which goes first.
func write(_ parts: [(name: String, mesh: Mesh)], as name: String, motion: Data? = nil) throws {
    var file = modelMark
    func add<T>(_ value: T) { withUnsafeBytes(of: value) { file.append(contentsOf: $0) } }
    if let motion {
        add(UInt32(motion.count))
        file.append(motion)
    }
    add(UInt32(parts.count))
    for (part, whole) in parts {
        let name = Data(part.utf8)
        add(UInt32(name.count))
        file.append(name)
        add(UInt32(whole.points.count))
        add(UInt32(whole.triangles.count))
        // In metres, as the model is, and to a thousandth of a mm: 16 bits of the way across the part.
        let (low, high) = whole.bounds
        let middle = (low + high) / 2, scale = (high - low).max() / 2
        for number in [middle.x, middle.y, middle.z, scale] { add(Float(number / 1_000)) }
        for i in 0..<3 { file.append(planes(whole.points.map { Int32((($0[i] - middle[i]) / scale * 32_767).rounded()) })) }
        for i in 0..<3 { file.append(planes(whole.normals.map { Int32(($0[i] * 32_767).rounded()) })) }
        file.append(planes(whole.triangles.flatMap { [$0.x, $0.y, $0.z] }))
    }
    print(name, parts.reduce(0) { $0 + $1.mesh.triangles.count }, "triangles")
    try file.write(to: model.deletingLastPathComponent().appending(path: "\(name).bin"), options: .atomic)
}

if CommandLine.arguments.count == 4 {
    let motion = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
    guard let turns = try JSONSerialization.jsonObject(with: motion) as? [String: Any], let axes = turns["axes"] as? [String: Any],
          let springs = turns["springs"] as? [String: Any] else { fail("\(CommandLine.arguments[3]) doesn't say how the movement turns") }
    var parts: [(name: String, mesh: Mesh)] = []
    for (name, mesh) in meshes(in: finer).sorted(by: { $0.key < $1.key }) where own[name] == nil || name == "Case_Back_Mesh" {
        guard let new = Mesh(mesh), let material = (mesh.submeshes?.firstObject as? MDLSubmesh)?.material?.name else {
            fail("\(name) must have one material")
        }
        // The part it belongs to, and its finish: Barrel_Steel_Brushed_Mesh is of the Barrel.
        let part = name.replacing("_\(material)_Mesh", with: "").replacing("DateWheel_Teeth_Mesh", with: "DateWheel")
        parts.append(("\(part)|\(material)", new))
    }
    let names = Set(parts.map { String($0.name.prefix { $0 != "|" }) })
    let hands: Set = ["HourHand", "MinuteHand", "SecondHand", "GmtHand"]
    for name in axes.keys.sorted() where !names.contains(name) && !hands.contains(name) { fail("The movement has no part \(name)") }
    for name in springs.keys.sorted() where springs[name] is [String: Any] && !names.contains(name) { fail("The movement has no spring \(name)") }
    try write(parts, as: finer.lastPathComponent.contains("detail") ? "movement-detail" : "movement", motion: motion)
    print(names.sorted().joined(separator: " "))
    exit(0)
}

if finer.pathExtension.lowercased() != "fbx" {
    var parts: [(name: String, mesh: Mesh)] = []
    for (name, mesh) in meshes(in: finer).sorted(by: { $0.key < $1.key }) {
        guard let old = own[name] else { print("\(name): not in the model, left out"); continue }
        guard let new = Mesh(mesh), let present = Mesh(old) else { print("\(name): has several materials, left out"); continue }
        // The lens is bent by the app, from the model's own.
        guard new.triangles.count > present.triangles.count, name != "Crystal_Cyclops_Mesh" else { continue }
        let (a, b) = (new.bounds, present.bounds)
        guard max(simd_abs(a.low - b.low).max(), simd_abs(a.high - b.high).max()) < 0.3 else {
            fail("\(name) isn't in the same place, or not as large, as in the model")
        }
        print(name, "had", present.triangles.count, "now", new.triangles.count)
        parts.append((name, new))
    }
    guard !parts.isEmpty else { fail("No mesh in it has a name of the model's and more triangles") }
    try write(parts, as: "detail")
    exit(0)
}

let bought = try pieces(in: finer)
let trimmed = sources.map { source in
    guard let mesh = own[source.part] else { fail("The model has no part \(source.part)") }
    let surface = Surface(mesh)
    return source.pieces.map { name in
        guard let piece = bought[name] else { fail("The file has no part \(name)") }
        return piece.trimmed(to: surface)
    }
}

for version in versions {
    let used = zip(sources, trimmed).filter { source, _ in !version.leavesOut.contains { source.part.hasPrefix($0) } }
    try write(used.map { source, pieces in
        var whole = Mesh()
        for piece in pieces {
            let lighter = simplified(piece, tolerance: version.tolerance), first = Int32(whole.points.count)
            whole.points += lighter.points
            whole.normals += lighter.normals
            whole.triangles += lighter.triangles.map { $0 &+ SIMD3(repeating: first) }
        }
        let had = (own[source.part]!.submeshes as? [MDLSubmesh] ?? []).reduce(0) { $0 + $1.indexCount / 3 }
        print(version.file, source.part, "bought", source.pieces.reduce(0) { $0 + bought[$1]!.triangles.count },
              "own", had, "now", whole.triangles.count)
        return (source.part, whole)
    }, as: version.file)
}
