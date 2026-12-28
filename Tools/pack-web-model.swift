#!/usr/bin/env swift
// Packs the 3D model for the website: only what is drawn, in a format of its own, compressed and encrypted.
//
// Usage: swift Tools/pack-web-model.swift
//
// Reads   Model/Rolex.rkassets, and Model/web-key, which is made the first time
//         Model/parts.bin, detail.bin, the smoother parts from Tools/make-detailed-parts.swift
// Writes  Website/watch.bin, Website/watch-detail.bin for the High detail setting, and Website/watch-key.js
//
// None of these belong in the main branch.
import CryptoKit
import Foundation
import RealityKit

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("error: \(reason)\n".utf8))
    exit(1)
}

/// What moves together, or is drawn together. Website/js/renderer.js has the same order.
enum Group: Int, CaseIterable {
    case body, dial, glass, lens, hour, minute, second, gmt, bezel, dateWheel
}

/// The finishes, in the order of the ones in Website/js/renderer.js.
let finishes = ["Steel_Polished", "Steel_Brushed", "Platinum", "Ceramic_Black", "Dial_Black", "Lacquer_Green", "Print_White",
                "Lume", "DateWheel_White", "DateWheel_Ink", "Rehaut_Steel", "Sapphire"]
/// Can be seen through the lens over the date.
let underLens: Set = ["Dial_Base_Mesh", "Dial_HourTicks_Mesh", "Dial_Print_Mesh", "Marker_Frames_Mesh", "Marker_Lumes_Mesh",
                      "Rehaut_Mesh"]
let turning: [String: Group] = ["HourHand": .hour, "MinuteHand": .minute, "SecondHand": .second, "GmtHand": .gmt,
                                "Bezel": .bezel, "DateWheel": .dateWheel]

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
        print(Group(rawValue: kind.group)!, finishes[kind.finish], piece.points.count, piece.triangles.count / 3)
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
    let compiled = work.appending(path: "Rolex.reality")
    let compiler = Process()
    compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    compiler.arguments = ["realitytool", "compile", "--platform", "macosx", "--deployment-target", "26.0",
                          "-o", compiled.path, root.appending(path: "Model/Rolex.rkassets").path]
    try compiler.run()
    compiler.waitUntilExit()
    guard compiler.terminationStatus == 0 else { fail("The model couldn't be compiled") }

    let watch = try await Entity(contentsOf: compiled)
    let keyFile = root.appending(path: "Model/web-key")
    if !files.fileExists(atPath: keyFile.path) {
        let made = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        guard files.createFile(atPath: keyFile.path, contents: made, attributes: [.posixPermissions: 0o600]) else {
            fail("Couldn't save \(keyFile.path)")
        }
    }
    let key = try Data(contentsOf: keyFile)
    guard key.count == 32 else { fail("The key at \(keyFile.path) isn't 32 bytes long") }
    try "export default [\(key.map(String.init).joined(separator: ","))];\n"
        .write(to: root.appending(path: "Website/watch-key.js"), atomically: true, encoding: .utf8)

    for (file, name) in [("parts", "watch"), ("detail", "watch-detail")] {
        smootherParts = smootherParts(in: try Data(contentsOf: root.appending(path: "Model/\(file).bin")))
        let body = try packed(watch)
        let packed = try (body as NSData).compressed(using: .zlib) as Data  // raw deflate
        try AES.GCM.seal(packed, using: SymmetricKey(data: key)).combined!
            .write(to: root.appending(path: "Website/\(name).bin"), options: .atomic)
        print("\(name): \(body.count) bytes, \(packed.count) packed")
    }
}

Task { @MainActor in
    do { try await pack() } catch { fail(error.localizedDescription) }
    exit(0)
}
RunLoop.main.run()
