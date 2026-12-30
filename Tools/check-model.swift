#!/usr/bin/env swift
// Checks a 3D model against docs/MODEL.md, before it's put into the app.
//
// Usage: swift Tools/check-model.swift [--outline] <model .usdz>
//
// With --outline, also prints the numbers that keep the watch clear of the clock. Writes nothing. Ends with 1 if the model wouldn't work.
import Foundation
import RealityKit
import simd

// MARK: - What the app looks for. The same as in WatchScene.swift, Magnifier.swift and WatchOrbit.swift

let turning = ["HourHand", "MinuteHand", "SecondHand", "GmtHand", "Bezel", "DateWheel"]
let meshes = ["Dial_Base_Mesh", "Dial_HourTicks_Mesh", "Dial_Print_Mesh", "Marker_Frames_Mesh", "Marker_Lumes_Mesh", "Rehaut_Mesh",
              "Crystal_Glass_Mesh", "Crystal_Cyclops_Mesh"]
let finishes: Set = ["Steel_Polished", "Steel_Brushed", "Platinum", "Ceramic_Black", "Dial_Black", "Lacquer_Green", "Print_White",
                     "Lume", "DateWheel_White", "DateWheel_Ink", "Rehaut_Steel", "Sapphire",
                     // Of a movement.
                     "Brass", "Ruby", "Steel_Blued"]

// MARK: - The report

@MainActor var errors = 0
@MainActor var warnings = 0
@MainActor func bad(_ text: String) { errors += 1; print("✗ \(text)") }
@MainActor func doubtful(_ text: String) { warnings += 1; print("! \(text)") }
@MainActor func good(_ text: String) { print("✓ \(text)") }

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("error: \(reason)\n".utf8))
    exit(1)
}

func mm(_ metres: Float) -> String { String(format: "%.2f mm", metres * 1_000) }

// MARK: - The model

/// As the app has it: stood up by MainScene.usda, with 3 o'clock at x, 12 at y and z out of the dial.
@MainActor
func opened(_ file: URL) async throws -> Entity {
    let files = FileManager.default
    let work = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try files.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: work) }
    guard files.fileExists(atPath: file.path) else { fail("There is no file at \(file.path)") }
    let assets = work.appending(path: "Checked.rkassets")
    try files.createDirectory(at: assets, withIntermediateDirectories: true)
    try files.copyItem(at: file, to: assets.appending(path: "model.\(file.pathExtension)"))
    try """
    #usda 1.0
    (
        defaultPrim = "Root"
        metersPerUnit = 1
        upAxis = "Y"
    )
    def Xform "Root"
    {
        def "watch" (
            prepend references = @model.\(file.pathExtension)@
        )
        {
            quatf xformOp:orient = (0.70710677, -0.70710677, 0, 0)
            uniform token[] xformOpOrder = ["xformOp:orient"]
        }
    }
    """.write(to: assets.appending(path: "MainScene.usda"), atomically: true, encoding: .utf8)
    let compiled = work.appending(path: "Checked.reality")
    let compiler = Process()
    compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    compiler.arguments = ["realitytool", "compile", "--platform", "macosx", "--deployment-target", "26.0",
                          "-o", compiled.path, assets.path]
    try compiler.run()
    compiler.waitUntilExit()
    guard compiler.terminationStatus == 0 else { fail("RealityKit can't read this model") }
    return try await Entity(contentsOf: compiled)
}

/// A mesh's points and triangles, in the scene.
struct Shape {
    var points: [SIMD3<Float>] = []
    var triangles: [UInt32] = []
    var low: SIMD3<Float> { points.reduce(points[0], simd_min) }
    var high: SIMD3<Float> { points.reduce(points[0], simd_max) }

    /// Of everything in an entity.
    @MainActor
    init?(_ entity: Entity) {
        add(entity)
        if points.isEmpty { return nil }
    }

    @MainActor
    private mutating func add(_ entity: Entity) {
        if let model = entity.components[ModelComponent.self] {
            let toScene = entity.transformMatrix(relativeTo: nil)
            for part in model.mesh.contents.models.flatMap(\.parts) {
                let first = UInt32(points.count)
                points += part.positions.elements.map {
                    let place = toScene * SIMD4($0, 1)
                    return [place.x, place.y, place.z]
                }
                triangles += (part.triangleIndices?.elements ?? []).map { $0 + first }
            }
        }
        for child in entity.children { add(child) }
    }

    /// Edges with only one triangle, which leave a hole.
    var openEdges: Int {
        // Points in the same place are the same one here.
        var known: [SIMD3<Int32>: UInt32] = [:]
        let same = points.enumerated().map { index, point -> UInt32 in
            let place = SIMD3<Int32>((point * 1_000_000).rounded(.toNearestOrEven))
            if let first = known[place] { return first }
            known[place] = UInt32(index)
            return UInt32(index)
        }
        var edges: [SIMD2<UInt32>: Int] = [:]
        for start in stride(from: 0, to: triangles.count - 2, by: 3) {
            let t = (0..<3).map { same[Int(triangles[start + $0])] }
            guard Set(t).count == 3 else { continue }
            for i in 0..<3 { edges[SIMD2(min(t[i], t[(i + 1) % 3]), max(t[i], t[(i + 1) % 3])), default: 0] += 1 }
        }
        return edges.values.count { $0 == 1 }
    }
}

/// How many of the triangles, by area, have their corners clockwise as seen from where their normals point.
@MainActor
func shareReversed(_ part: MeshResource.Part) -> Float {
    guard let normals = part.normals?.elements, let triangles = part.triangleIndices?.elements else { return 0 }
    let points = part.positions.elements
    var all: Float = 0, wrong: Float = 0
    for start in stride(from: 0, to: triangles.count - 2, by: 3) {
        let (a, b, c) = (Int(triangles[start]), Int(triangles[start + 1]), Int(triangles[start + 2]))
        let across = simd_cross(points[b] - points[a], points[c] - points[a])
        all += simd_length(across)
        if simd_dot(across, normals[a] + normals[b] + normals[c]) < 0 { wrong += simd_length(across) }
    }
    return all > 0 ? wrong / all : 0
}

/// Prints what WatchModel.swift and Website/js/outlines.js have to know of the watch, so that it stays clear of the clock.
@MainActor
func printOutline(of whole: Shape, _ byName: [String: [Entity]]) {
    guard let bezel = byName["Bezel"]?.first.flatMap(Shape.init) else { return }
    let crown = byName["Crown_Mesh"]?.first.flatMap(Shape.init)
    /// In tenths of a mm, away from the watch.
    func away(_ value: Float) -> String {
        String(format: "%.4f", (value > 0 ? (value * 10_000).rounded(.up) : (value * 10_000).rounded(.down)) / 10_000)
    }
    // Seen from the side: the outline that touches it from so many directions, which goes round all of it.
    let count = 20
    let directions = (0..<count).map { step -> SIMD2<Float> in
        let angle = Float(step) / Float(count) * 2 * .pi
        return [cos(angle), sin(angle)]
    }
    // The bezel, and what is inside it, is told by its own numbers.
    let round = bezel.high.x + 0.0001
    let points = whole.points.filter { simd_length(SIMD2($0.x, $0.y)) > round || $0.z < bezel.low.z }
    let side = points.map { SIMD2($0.y, $0.z) }
    let reach = directions.map { direction in side.lazy.map { simd_dot($0, direction) }.max()! }
    let corners = (0..<count).map { i -> SIMD2<Float> in
        let (a, b, ra, rb) = (directions[i], directions[(i + 1) % count], reach[i], reach[(i + 1) % count])
        let area = a.x * b.y - a.y * b.x
        return [(ra * b.y - rb * a.y) / area, (a.x * rb - b.x * ra) / area]
    }
    var rows: [[String]] = []
    for (i, corner) in corners.enumerated() {
        // As wide as the watch is anywhere between this corner and the two beside it.
        let near = max(simd_distance(corner, corners[(i + 1) % count]), simd_distance(corner, corners[(i + count - 1) % count]), 0.004)
        let half = zip(points, side).lazy.filter { simd_distance($0.1, corner) < near }.map { abs($0.0.x) }.max() ?? 0
        rows.append([away(min(half, bezel.high.x)), away(corner.x), away(corner.y)])
    }
    let ring = [away(bezel.high.x), away(bezel.high.z), away(bezel.low.z)]
    let end = crown.map { [away($0.high.x), away(($0.high.y - $0.low.y) / 2), String(format: "%.4f", ($0.high.z + $0.low.z) / 2)] }
        ?? ring
    print("\nFor WatchModel.swift")
    print("        bezel: (\(ring.joined(separator: ", "))),\n        crown: (\(end.joined(separator: ", "))),\n        ring: [")
    for start in stride(from: 0, to: rows.count, by: 4) {
        print("            " + rows[start..<min(start + 4, rows.count)].map { "(\($0.joined(separator: ", ")))," }.joined(separator: " "))
    }
    print("        ]\n\nFor Website/js/outlines.js")
    print("  outline([\(ring.joined(separator: ", "))], [\(end.joined(separator: ", "))], [")
    for start in stride(from: 0, to: rows.count, by: 4) {
        print("    " + rows[start..<min(start + 4, rows.count)].map { "[\($0.joined(separator: ", "))]," }.joined(separator: " "))
    }
    print("  ]),")
}

// MARK: - The checks

@MainActor
func check(_ watch: Entity) {
    var all: [Entity] = []
    func collect(_ entity: Entity) {
        all.append(entity)
        for child in entity.children { collect(child) }
    }
    collect(watch)
    let byName = Dictionary(grouping: all, by: \.name)

    print("\nNames")
    let before = errors
    for name in turning + meshes where byName[name] == nil {
        let near = byName.keys.first { $0.lowercased().filter(\.isLetter) == name.lowercased().filter(\.isLetter) }
        bad("\(name) is missing." + (near.map { " Is it \($0)?" } ?? ""))
    }
    for name in turning + meshes + ["Watch"] where (byName[name]?.count ?? 0) > 1 { bad("\(name) is there \(byName[name]!.count) times") }
    for name in meshes where byName[name]?.first.map({ $0.components[ModelComponent.self] == nil }) == true {
        if name == "Crystal_Cyclops_Mesh" { bad("\(name) isn't a mesh") } else { doubtful("\(name) is empty") }
    }
    if errors == before { good("All \(turning.count + meshes.count) names are there") }
    if byName["Watch"] == nil { doubtful("There is no group Watch round everything. High detail and the website need it") }

    print("\nMeshes and materials")
    let drawn = all.filter { $0.components[ModelComponent.self] != nil }
    var triangles = 0, unknown: Set<String> = [], unlit: [String] = [], mixed: [String] = [], reversed: [String] = []
    for entity in drawn {
        let model = entity.components[ModelComponent.self]!
        let parts = model.mesh.contents.models.flatMap(\.parts)
        triangles += parts.reduce(0) { $0 + ($1.triangleIndices?.count ?? 0) / 3 }
        if parts.contains(where: { $0.normals == nil }) { unlit.append(entity.name) }
        if model.materials.count > 1 { mixed.append(entity.name) }
        let share = parts.map(shareReversed).max() ?? 0
        if share > 0.05 { reversed.append("\(entity.name) (\(Int((share * 100).rounded()))%)") }
        for material in model.materials {
            let name = (material as? PhysicallyBasedMaterial)?.name ?? "one without a name"
            if !finishes.contains(name) { unknown.insert("\(name), on \(entity.name)") }
        }
    }
    if unknown.isEmpty { good("The app knows every material") }
    for name in unknown.sorted() { bad("Unknown material: \(name)") }
    if unlit.isEmpty { good("Every mesh has normals") } else { bad("No normals: \(unlit.joined(separator: ", "))") }
    if reversed.isEmpty { good("Triangles face the same way as their normals") }
    else { bad("Triangles face the other way than their normals: \(reversed.joined(separator: ", "))") }
    if mixed.count > 3 { doubtful("\(mixed.count) meshes have several materials, which costs more to draw: \(mixed.joined(separator: ", "))") }
    if triangles > 500_000 { doubtful("\(triangles) triangles. Up to 500,000 has been tested") } else { good("\(triangles) triangles in \(drawn.count) meshes") }

    guard let whole = Shape(watch) else { return bad("There is nothing to see") }
    print("\nSize and direction")
    let size = whole.high - whole.low
    guard (0.02...0.08).contains(size.x) else {
        return bad("The watch is \(mm(size.x)) wide. The file has to be in metres, at real size: 1 unit is 1 metre")
    }
    guard let dial = byName["Dial_Base_Mesh"]?.first.flatMap(Shape.init) else { return }
    let dialSize = dial.high - dial.low
    guard dialSize.z < min(dialSize.x, dialSize.y) / 3 else {
        return bad("The dial doesn't face the right way. In the file it must face −Y, with 12 o'clock at +Z")
    }
    let middle = (dial.high + dial.low) / 2
    if max(abs(middle.x), abs(middle.y)) > 0.0003 { bad("The middle of the dial is \(mm(middle.x)) right and \(mm(middle.y)) up from 0") }
    if abs(dial.high.z) > 0.0013 && abs(dial.low.z) > 0.0013 { bad("The dial is \(mm(dial.high.z)) in front of 0") }
    if let glass = byName["Crystal_Glass_Mesh"]?.first.flatMap(Shape.init) {
        if glass.low.z < dial.low.z { bad("The glass is behind the dial. The watch faces the wrong way, or the glass is in the wrong place") }
        else { good("The dial faces the front") }
    }
    good("\(mm(size.x)) wide with the crown")
    if CommandLine.arguments.contains("--outline") { printOutline(of: whole, byName) } else {
        // The outlines in WatchModel.swift keep about this much clear of the clock.
        let known = (low: SIMD3<Float>(-0.0204, -0.0356, -0.0580), high: SIMD3<Float>(0.0238, 0.0350, 0.0027))
        let beyond = max((whole.high - known.high).max(), (known.low - whole.low).max())
        if beyond > 0.0005 { doubtful("It reaches \(mm(beyond)) further than the watches there are. Use --outline, and see Size in docs/MODEL.md") }
    }

    print("\nMoving parts")
    let moving = errors
    for name in turning {
        guard let entity = byName[name]?.first else { continue }
        guard let shape = Shape(entity) else { doubtful("\(name) is empty, so nothing will move there"); continue }
        // The app replaces the part's own turn, about its own origin, on the axis into the dial.
        if abs(entity.orientation.real) < 0.99999 { bad("\(name) has a rotation of its own. Apply it") }
        let place = entity.position(relativeTo: nil)
        if max(abs(place.x), abs(place.y)) > 0.00005 { bad("\(name) has its origin \(mm(place.x)) right and \(mm(place.y)) up from the middle of the dial") }
        if let parent = entity.parent {
            let axis = parent.transformMatrix(relativeTo: nil) * SIMD4<Float>(0, 1, 0, 0)
            if axis.z > -0.999 * simd_length(axis) { bad("\(name) would turn about the wrong axis. Something around it is rotated") }
        }
        if name.hasSuffix("Hand") {
            // A seconds hand reaches the other side too, but not as far.
            let tip = shape.points.max { simd_length_squared(SIMD2($0.x, $0.y)) < simd_length_squared(SIMD2($1.x, $1.y)) }!
            let angle = atan2(tip.x, tip.y) * 180 / .pi
            // The corners of a broad tip are a little to the side.
            if abs(angle) > 10 { bad(String(format: "\(name) points %.0f° from 12 o'clock", angle)) }
        } else {
            let off = (shape.low + shape.high) / 2
            if max(abs(off.x), abs(off.y)) > 0.0003 { bad("\(name) isn't round the middle of the dial") }
        }
    }
    let hands = ["HourHand", "MinuteHand", "SecondHand", "GmtHand"].compactMap { name in
        byName[name]?.first.flatMap(Shape.init).map { (name: name, low: $0.low.z, high: $0.high.z) }
    }.sorted { $0.low < $1.low }
    for (back, front) in zip(hands, hands.dropFirst()) where back.high > front.low {
        bad("\(back.name) and \(front.name) go through each other")
    }
    if let glass = byName["Crystal_Glass_Mesh"]?.first.flatMap(Shape.init), let front = hands.last, front.high > glass.low.z {
        bad("\(front.name) goes through the glass")
    }
    if let wheel = byName["DateWheel"]?.first.flatMap(Shape.init), wheel.high.z > dial.high.z { bad("The date wheel is in front of the dial") }
    if let bezel = byName["Bezel"]?.first.flatMap(Shape.init), !(0.019...0.0212).contains(bezel.high.x) {
        doubtful("The bezel's radius is \(mm(bezel.high.x)). Change `ring` in WatchOrbit.swift, or it can't be held by its edge")
    }
    if errors == moving { good("They turn about the middle of the dial, clear of each other, and the hands point to 12") }

    if let lens = byName["Crystal_Cyclops_Mesh"]?.first.flatMap(Shape.init) {
        print("\nLens over the date")
        let place = (lens.low + lens.high) / 2, before = errors
        if place.x < 0.003 || abs(place.y) > 0.002 { bad("It's \(mm(place.x)) right and \(mm(place.y)) up. It has to be at 3 o'clock") }
        if lens.low.z < (hands.last?.high ?? 0) { bad("It's in the way of the hands") }
        if lens.openEdges > 0 { doubtful("It isn't closed all round (\(lens.openEdges) open edges)") }
        if errors == before { good("It's at 3 o'clock, in front of the hands") }
    }
}

@MainActor
func run() async throws {
    guard let file = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("--") }) else { fail("Say which model to check") }
    check(try await opened(URL(fileURLWithPath: file)))
    print("""

    Look at these yourself, in the app:
      the triangle of the bezel is at 12, and the date wheel shows today's date in the window
      the print and the markers are readable, and nothing flickers where two surfaces lie together

    """)
    print(errors > 0 ? "It won't work yet: \(errors) wrong, \(warnings) doubtful." : warnings > 0 ? "It works, with \(warnings) to look at." : "It's ready.")
    exit(errors > 0 ? 1 : 0)
}

Task { @MainActor in
    do { try await run() } catch { fail(error.localizedDescription) }
}
RunLoop.main.run()
