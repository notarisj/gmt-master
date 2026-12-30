#!/usr/bin/env swift
// Packs the 3D models for the website: only what is drawn, in a format of its own, compressed and encrypted.
//
// Usage: swift Tools/pack-web-model.swift
//
// Run Tools/seal-model.swift first, which makes the finer parts.
//
// Reads   the model in Sample Watch, and the one in Model if there is one
//         parts.bin, detail.bin beside them, the smoother parts, if there are any for them
//         movement.bin, movement-detail.bin beside those, the movement inside, if there is one
//         Model/web-key, which is made the first time
// Writes  Website/sample.bin, watch.bin, and sample-detail.bin, watch-detail.bin for High detail
//         Website/sample-movement.bin, sample-movement-detail.bin, for those who look inside
//         Website/watch-key.js
//
// None of what it writes belongs in the main branch.
import CryptoKit
import Foundation
import RealityKit

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("error: \(reason)\n".utf8))
    exit(1)
}

/// Tells the model from any other. Parts made for another one don't fit it, and are left alone.
func mark(of model: URL) throws -> Data {
    let inside = try FileManager.default.contentsOfDirectory(at: model, includingPropertiesForKeys: nil)
    guard let file = inside.first(where: { ["usdz", "usdc", "usd"].contains($0.pathExtension) }) else { fail("There is no model in \(model.path)") }
    return Data(SHA256.hash(data: try Data(contentsOf: file)))
}

/// What moves together, or is drawn together. Website/js/renderer.js has the same order.
enum Group: Int, CaseIterable {
    case body, dial, glass, lens, hour, minute, second, gmt, bezel, dateWheel
    /// Only of a watch with a movement, to be taken off it.
    case bracelet, back, crown, gaskets, posts
}

/// Its parts have numbers of their own, from here on.
let firstOfMovement = 100

/// The finishes, in the order of the ones in Website/js/renderer.js.
let finishes = ["Steel_Polished", "Steel_Brushed", "Platinum", "Ceramic_Black", "Dial_Black", "Lacquer_Green", "Print_White",
                "Lume", "DateWheel_White", "DateWheel_Ink", "Rehaut_Steel", "Sapphire", "Brass", "Ruby", "Steel_Blued"]
/// Can be seen through the lens over the date.
let underLens: Set = ["Dial_Base_Mesh", "Dial_HourTicks_Mesh", "Dial_Print_Mesh", "Marker_Frames_Mesh", "Marker_Lumes_Mesh",
                      "Rehaut_Mesh"]
let turning: [String: Group] = ["HourHand": .hour, "MinuteHand": .minute, "SecondHand": .second, "GmtHand": .gmt,
                                "Bezel": .bezel, "DateWheel": .dateWheel]
let removable: [String: Group] = ["Bracelet_Links_Polished_Mesh": .bracelet, "Bracelet_Links_Brushed_Mesh": .bracelet,
                                  "Clasp_Polished_Mesh": .bracelet, "Clasp_Brushed_Mesh": .bracelet, "Case_SpringBars_Mesh": .bracelet,
                                  "Case_Back_Mesh": .back, "Crown_Mesh": .crown, "Crystal_Gaskets_Mesh": .gaskets,
                                  "HandPosts_Mesh": .posts]
@MainActor var hasMovement = false

struct Piece {
    var points: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var triangles: [UInt32] = []
}

struct Kind: Hashable {
    var group: Int
    var finish: Int
}

@MainActor var pieces: [Kind: Piece] = [:]
/// By name, what goes in place of the model's own.
@MainActor var smootherParts: [String: Piece] = [:]

/// Reads what Tools/make-detailed-parts.swift writes, as WatchParts.swift does.
func smootherParts(in file: Data) -> [String: Piece] {
    var place = 0
    func number() -> UInt32 {
        defer { place += 4 }
        return file.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: place, as: UInt32.self) }
    }
    func values(_ count: Int) -> [Int32] {
        defer { place += 3 * count }
        return file.withUnsafeBytes { bytes in
            var last: Int32 = 0
            return (0..<count).map { i in
                let (low, middle, high) = (bytes[place + i], bytes[place + count + i], bytes[place + 2 * count + i])
                last &+= Int32(low) | Int32(middle) << 8 | Int32(Int8(bitPattern: high)) << 16
                return last
            }
        }
    }
    var parts: [String: Piece] = [:]
    for _ in 0..<number() {
        let length = Int(number())
        let name = String(decoding: file[place..<place + length], as: UTF8.self)
        place += length
        let points = Int(number()), triangles = Int(number())
        let box = (0..<4).map { _ in Float(bitPattern: number()) }
        let places = (0..<3).map { _ in values(points) }, directions = (0..<3).map { _ in values(points) }
        parts[name] = Piece(
            points: (0..<points).map { i in
                SIMD3(Float(places[0][i]), Float(places[1][i]), Float(places[2][i])) / 32_767 * box[3] + [box[0], box[1], box[2]]
            },
            normals: (0..<points).map { i in
                simd_normalize(SIMD3(Float(directions[0][i]), Float(directions[1][i]), Float(directions[2][i])))
            },
            triangles: values(3 * triangles).map(UInt32.init)
        )
    }
    return parts
}

@MainActor
func collect(_ entity: Entity, in root: Entity, of whole: Entity, group: Group) {
    var group = turning[entity.name] ?? group
    if let model = entity.components[ModelComponent.self] {
        if underLens.contains(entity.name) { group = .dial }
        if hasMovement, let other = removable[entity.name] { group = other }
        if entity.name == "Crystal_Glass_Mesh" { group = .glass }
        if entity.name == "Crystal_Cyclops_Mesh" { group = .lens }
        let smoother = smootherParts.removeValue(forKey: entity.name)
        // The places in those are the whole model's.
        let toRoot = (smoother == nil ? entity : whole).transformMatrix(relativeTo: root)
        for part in model.mesh.contents.models.flatMap(\.parts) {
            let name = (model.materials[part.materialIndex] as? PhysicallyBasedMaterial)?.name ?? ""
            guard let finish = finishes.firstIndex(of: name) else { fail("\(entity.name) has an unknown finish, \(name)") }
            guard let triangles = smoother?.triangles ?? part.triangleIndices?.elements,
                  let normals = smoother?.normals ?? part.normals?.elements else { fail("\(entity.name) can't be read") }
            var piece = pieces[Kind(group: group.rawValue, finish: finish)] ?? Piece()
            let first = UInt32(piece.points.count)
            for point in smoother?.points ?? part.positions.elements {
                let place = toRoot * SIMD4(point, 1)
                piece.points.append([place.x, place.y, place.z])
            }
            for normal in normals {
                let direction = toRoot * SIMD4(normal, 0)
                piece.normals.append(simd_normalize([direction.x, direction.y, direction.z]))
            }
            piece.triangles += triangles.map { $0 + first }
            pieces[Kind(group: group.rawValue, finish: finish)] = piece
            if smoother != nil { break }
        }
    }
    for child in entity.children { collect(child, in: root, of: whole, group: group) }
}

/// Differences between neighbours, low bytes and then high ones: much easier to compress.
func planes(_ values: [Int32]) -> Data {
    var last: Int32 = 0
    let steps = values.map { value -> UInt16 in
        defer { last = value }
        return UInt16(truncatingIfNeeded: value - last)
    }
    return Data(steps.map { UInt8($0 & 255) } + steps.map { UInt8($0 >> 8) })
}

/// Points in the order in which they're used, and none twice. In as many pieces as it takes to number them with 16 bits.
func ordered(_ whole: Piece) -> [Piece] {
    var ordered: [Piece] = [], piece = Piece(), places: [SIMD8<Float>: UInt32] = [:]
    for start in stride(from: 0, to: whole.triangles.count, by: 3) {
        if piece.points.count > 65_533 {
            ordered.append(piece)
            piece = Piece()
            places = [:]
        }
        for corner in whole.triangles[start..<start + 3].map(Int.init) {
            let point = whole.points[corner], normal = whole.normals[corner]
            let id = SIMD8(point.x, point.y, point.z, normal.x, normal.y, normal.z, 0, 0)
            if places[id] == nil {
                places[id] = UInt32(piece.points.count)
                piece.points.append(point)
                piece.normals.append(normal)
            }
            piece.triangles.append(places[id]!)
        }
    }
    return ordered + [piece]
}

/// A direction as a point on an octahedron laid flat.
func folded(_ n: SIMD3<Float>) -> SIMD2<Float> {
    let sum = abs(n.x) + abs(n.y) + abs(n.z)
    let p = SIMD2(n.x, n.y) / max(sum, 1e-9)
    guard n.z < 0 else { return p }
    return [(1 - abs(p.y)) * (p.x >= 0 ? 1 : -1), (1 - abs(p.x)) * (p.y >= 0 ? 1 : -1)]
}

/// For each piece: group, finish, points, corners; its middle and scale; then the points, normals and triangles.
@MainActor
func packed(_ watch: Entity) throws -> Data {
    let holder = Entity()
    holder.addChild(watch)
    pieces = [:]
    guard let whole = watch.findEntity(named: "Watch") else { fail("The model has no part Watch") }
    collect(watch, in: holder, of: whole, group: .body)
    guard smootherParts.isEmpty else { fail("The model has no part \(smootherParts.keys.joined(separator: ", "))") }

    return written(pieces)
}

/// The movement: how it moves and the names of its parts, as JSON after its length, then the pieces.
@MainActor
func packedMovement(_ file: Data) throws -> Data {
    let motionEnd = 4 + Int(file.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
    let motion = try JSONSerialization.jsonObject(with: file[(file.startIndex + 4)..<(file.startIndex + motionEnd)])
    // The places in the file are those of a watch on its back. Upright, its z axis is up and the dial faces us.
    func upright(_ v: SIMD3<Float>) -> SIMD3<Float> { [v.x, v.z, -v.y] }
    var names: [String] = []
    var pieces: [Kind: Piece] = [:]
    for (name, part) in smootherParts(in: Data(file.dropFirst(motionEnd))).sorted(by: { $0.key < $1.key }) {
        let halves = name.split(separator: "|").map(String.init)
        guard let finish = finishes.firstIndex(of: halves[1]) else { fail("\(halves[0]) has an unknown finish, \(halves[1])") }
        if names.last != halves[0] { names.append(halves[0]) }
        pieces[Kind(group: firstOfMovement + names.count - 1, finish: finish)] =
            Piece(points: part.points.map(upright), normals: part.normals.map(upright), triangles: part.triangles)
    }
    let head = try JSONSerialization.data(withJSONObject: ["parts": names, "motion": withoutNotes(motion)], options: .sortedKeys)
    return withUnsafeBytes(of: UInt32(head.count)) { Data($0) } + head + written(pieces)
}

/// What only people read stays out.
func withoutNotes(_ value: Any) -> Any {
    guard let table = value as? [String: Any] else { return value }
    return table.filter { !["note", "about", "estimates", "drawn_only"].contains($0.key) }.mapValues(withoutNotes)
}

@MainActor
func written(_ pieces: [Kind: Piece]) -> Data {
    var body = Data()
    func add<T>(_ value: T) { withUnsafeBytes(of: value) { body.append(contentsOf: $0) } }
    let kinds = pieces.keys.sorted { ($0.group, $0.finish) < ($1.group, $1.finish) }
    let all = kinds.flatMap { kind in ordered(pieces[kind]!).map { (kind, $0) } }
    add(UInt32(all.count))
    for (kind, piece) in all {
        let low = piece.points.reduce(piece.points[0], simd_min), high = piece.points.reduce(piece.points[0], simd_max)
        let middle = (low + high) / 2, scale = max((high - low).max() / 2, 1e-6)
        add(UInt32(kind.group)); add(UInt32(kind.finish))
        add(UInt32(piece.points.count)); add(UInt32(piece.triangles.count))
        add(middle.x); add(middle.y); add(middle.z); add(scale)
        for axis in 0..<3 {
            body.append(planes(piece.points.map { Int32((($0[axis] - middle[axis]) / scale * 32_767).rounded()) }))
        }
        let normals = piece.normals.map(folded)
        for axis in 0..<2 { body.append(planes(normals.map { Int32(($0[axis] * 32_767).rounded()) })) }
        body.append(planes(piece.triangles.map { Int32($0) }))
        if let group = Group(rawValue: kind.group) { print(group, finishes[kind.finish], piece.points.count, piece.triangles.count / 3) }
    }
    return body
}

@MainActor
func pack() async throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let files = FileManager.default
    let work = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try files.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: work) }
    let keyFile = root.appending(path: "Model/web-key")
    if !files.fileExists(atPath: keyFile.path) {
        try files.createDirectory(at: keyFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let made = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        guard files.createFile(atPath: keyFile.path, contents: made, attributes: [.posixPermissions: 0o600]) else {
            fail("Couldn't save \(keyFile.path)")
        }
    }
    let key = try Data(contentsOf: keyFile)
    guard key.count == 32 else { fail("The key at \(keyFile.path) isn't 32 bytes long") }

    /// In MB, by the name of the file, for the website to know what there is.
    var sizes: [String] = []
    for (folder, name) in [("Model", "watch"), ("Sample Watch", "sample")] {
        for kind in ["", "-detail", "-movement", "-movement-detail"] { try? files.removeItem(at: root.appending(path: "Website/\(name)\(kind).bin")) }
        let folder = root.appending(path: folder)
        let inside = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        guard let model = inside.first(where: { $0.pathExtension == "rkassets" }) else { continue }
        let watch = try await compiled(model, in: work), modelMark = try mark(of: model)
        func made(_ name: String) -> Data? {
            (try? Data(contentsOf: folder.appending(path: "\(name).bin"))).flatMap { $0.prefix(32) == modelMark ? Data($0.dropFirst(32)) : nil }
        }
        func save(_ body: Data, as name: String) throws {
            let packed = try (body as NSData).compressed(using: .zlib) as Data  // raw deflate
            try AES.GCM.seal(packed, using: SymmetricKey(data: key)).combined!
                .write(to: root.appending(path: "Website/\(name).bin"), options: .atomic)
            sizes.append("\"\(name)\": \(max((Double(packed.count) / 100_000).rounded() / 10, 0.1))")
            print("\(name): \(body.count) bytes, \(packed.count) packed")
        }
        hasMovement = made("movement") != nil
        if !hasMovement, files.fileExists(atPath: folder.appending(path: "watch-movement.usdz").path) { fail("Run Tools/seal-model.swift first") }
        for (file, kind) in [("parts", ""), ("detail", "-detail")] {
            let parts = made(file)
            if kind == "-detail", parts == nil {
                if files.fileExists(atPath: folder.appending(path: "watch-detail.usdz").path) { fail("Run Tools/seal-model.swift first") }
                break
            }
            smootherParts = parts.map { smootherParts(in: $0) } ?? [:]
            try save(packed(watch), as: name + kind)
        }
        for (file, kind) in [("movement", "-movement"), ("movement-detail", "-movement-detail")] {
            if let movement = made(file) { try save(packedMovement(movement), as: name + kind) }
        }
    }
    try "export default [\(key.map(String.init).joined(separator: ","))];\nexport const sizes = { \(sizes.joined(separator: ", ")) };\n"
        .write(to: root.appending(path: "Website/watch-key.js"), atomically: true, encoding: .utf8)
}

/// As Xcode does it.
@MainActor
func compiled(_ model: URL, in work: URL) async throws -> Entity {
    let compiled = work.appending(path: "\(UUID().uuidString).reality")
    let compiler = Process()
    compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    compiler.arguments = ["realitytool", "compile", "--platform", "macosx", "--deployment-target", "26.0",
                          "-o", compiled.path, model.path]
    try compiler.run()
    compiler.waitUntilExit()
    guard compiler.terminationStatus == 0 else { fail("The model in \(model.path) couldn't be compiled") }
    return try await Entity(contentsOf: compiled)
}

Task { @MainActor in
    do { try await pack() } catch { fail(error.localizedDescription) }
    exit(0)
}
RunLoop.main.run()
