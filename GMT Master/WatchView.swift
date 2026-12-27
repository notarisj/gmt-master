import SwiftUI
import RealityKit

// The saver bundle — must NOT use Bundle.main, which resolves to the host process
// (ScreenSaverEngine) at runtime, not the .saver bundle that contains our assets.
private let saverBundle = Bundle(for: GMT_MasterView.self)

// ─────────────────────────────────────────────────────────────────────────────
// Reference-type container so the RealityView make/update closures always
// share the same live entity references, regardless of how many times SwiftUI
// copies the WatchView struct across renders.
// ─────────────────────────────────────────────────────────────────────────────
private final class WatchState {
    var anchor: Entity?          // receives the 3/4-view rotation each frame
    var watch:  Entity?          // the loaded USDZ root — searched for hand children
    var dateCircle: Entity?      // the DateCircle wheel entity
    var secondHand: Entity?      // cached reference — resolved once, reused every frame
    var minuteHand: Entity?
    var hourHand: Entity?
    var gmtHand: Entity?         // 24-hour GMT hand
    var handsResolved = false    // true after first hand-lookup attempt
    var lastDay: Int = 0         // 0 = not yet initialised; triggers first-load snap
    var diagPrinted = false      // print hand-finding diagnostics only once
}

struct WatchView: View {

    let isWatchOnRight: Bool
    var yawStart: Date = .distantPast  // wall-clock time when the current fade-in began
    var yawDuration: Double = 1.2      // must match TimeManager.slideInDuration

    // Adjust these if the hands behave unexpectedly:
    //   (0,1,0) → face-normal = +Y in the USDZ (Y-up tool, watch lying flat)
    //   (0,0,1) → face-normal = +Z  (Z-up or baked-transform convention)
    //   Negate the angle multipliers in tickHands() if hands spin backwards.
    private let handAxis = SIMD3<Float>(0, 1, 0)

    // ±π/4.5 ≈ ±40° side-tilt for the 3/4-view angle.
    private let yaw:   Float = .pi / 4.5
    private let pitch: Float = 0

    // Increase to shrink the watch on screen (e.g. 2.5 → ~50 % fill).
    private let cameraMultiplier: Double = 2.2

    @State private var ws = WatchState()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 60.0)) { context in
            let frameDate = context.date          // ← new value every frame

            RealityView { content in
                for light in makeLights() { content.add(light) }
                do {
                    let (anchor, watch) = try await loadWatch()
                    ws.anchor = anchor
                    ws.watch  = watch
                    content.add(anchor)
                    content.add(makeCameraFitting(anchor))
                } catch {
                    print("WatchView ▸ load failed: \(error.localizedDescription)")
                }
            } update: { _ in
                _ = frameDate               // captured value changes every frame → forces update
                // Single Date() capture per frame — reused for yaw, hand ticking, and date wheel.
                let now = Date()
                let elapsed  = max(0, now.timeIntervalSince(yawStart))
                let t        = min(elapsed / yawDuration, 1.0)
                let easedT   = Float(1.0 - pow(1.0 - t, 2.0))  // easeOut: fast start, settles smoothly
                let side: Float  = isWatchOnRight ? -1 : 1
                let currentYaw   = side * yaw * easedT
                let yawQ         = simd_quatf(angle: currentYaw,  axis: SIMD3<Float>(0, 1, 0))
                let pitchQ       = simd_quatf(angle: pitch,        axis: SIMD3<Float>(1, 0, 0))
                ws.anchor?.orientation = yawQ * pitchQ

                if let watch = ws.watch { tickHands(on: watch, now: now) }
                updateDateCircle(now: now)
            }
        }
        .background(Color.black)
    }

    // MARK: - Camera (auto-fit)

    private func makeCameraFitting(_ entity: Entity) -> Entity {
        let bounds   = entity.visualBounds(recursive: true, relativeTo: nil)
        let maxDim   = max(bounds.extents.x, bounds.extents.y, bounds.extents.z)
        let distance = Double(maxDim) * cameraMultiplier

        let cam = Entity()
        cam.components.set(PerspectiveCameraComponent(
            near: Float(distance * 0.001),
            far:  Float(distance * 200),
            fieldOfViewInDegrees: 45
        ))
        cam.position = bounds.center + SIMD3<Float>(0, 0, Float(distance))
        return cam
    }

    // MARK: - Lighting

    private func makeLights() -> [Entity] {
        func make(_ from: SIMD3<Float>, intensity: Float, color: NSColor = .white) -> Entity {
            let e = Entity()
            e.components.set(DirectionalLightComponent(color: color, intensity: intensity))
            e.look(at: .zero, from: from, relativeTo: nil)
            return e
        }
        let cool = NSColor(red: 0.88, green: 0.92, blue: 1.0, alpha: 1)
        return [
            // ── Dial: steep elevation — specular reflects upward, never at camera ─
            // At 40° yaw the crystal normal is (±0.64, 0, 0.77). A horizontal light
            // (Y≈0) hits that normal at exactly the camera-reflection angle. Adding
            // large Y pushes the specular lobe downward/upward out of the view frustum.
            make(SIMD3( 0,    1.2,  0.5), intensity: 4_500),            // top-front dial key

            // ── Bezel ring: elevated so crystal specular deflects away from viewer ─
            make(SIMD3(-1.0,  1.5,  0.05), intensity: 6_000, color: cool), // upper-left  arc
            make(SIMD3( 1.0,  1.5,  0.05), intensity: 5_500, color: cool), // upper-right arc
            make(SIMD3( 0,    1.0,  0.05), intensity: 5_500),            // top arc + lug tops
            make(SIMD3(-0.7,  1.5,  0.05), intensity: 3_000, color: cool), // upper-left diagonal

            // ── Back hemisphere (bracelet fill) ──────────────────────────────────
            make(SIMD3( 0,    0.2, -1.0), intensity: 4_000),            // back-centre
            make(SIMD3(-0.7,  0.1, -0.7), intensity: 2_000),            // back-left
            make(SIMD3( 0.7,  0.1, -0.7), intensity: 2_000),            // back-right
        ]
    }

    // MARK: - Model loading

    private func loadWatch() async throws -> (anchor: Entity, watch: Entity) {
        // Strategy A – compiled .reality bundle (Xcode processes .rkassets)
        for name in ["Rolex", "MainScene"] {
            if let entity = try? await Entity(named: name, in: saverBundle) {
                print("WatchView ▸ loaded '\(name)' ✓")
                entity.name = "Watch"
                printHierarchy(entity)
                ws.dateCircle = entity.findEntity(named: "DateCircle")
                print("WatchView ▸ DateCircle \(ws.dateCircle == nil ? "NOT found" : "found ✓")")

                let anchor = Entity()
                anchor.name = "WatchAnchor"
                anchor.addChild(entity)
                return (anchor, entity)
            }
        }

        // Strategy B/C – raw USDZ fallback
        let url = saverBundle.url(forResource: "Rolex", withExtension: "usdz",
                                  subdirectory: "Rolex.rkassets")
               ?? saverBundle.url(forResource: "Rolex", withExtension: "usdz")
        if let url {
            let entity = try await Entity(contentsOf: url)
            entity.name = "Watch"
            entity.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
            entity.scale = SIMD3<Float>(repeating: 0.001)
            printHierarchy(entity)

            let anchor = Entity()
            anchor.name = "WatchAnchor"
            anchor.addChild(entity)
            return (anchor, entity)
        }

        throw CocoaError(.fileNoSuchFile)
    }

    /// Prints the entity-name tree up to 6 levels deep.
    private func printHierarchy(_ e: Entity, depth: Int = 0) {
        let indent = String(repeating: "  ", count: depth)
        print("WatchView ▸ \(indent)[\(e.name)]")
        guard depth < 6 else {
            if !e.children.isEmpty {
                print("WatchView ▸ \(indent)  … (\(e.children.count) children)")
            }
            return
        }
        for child in e.children { printHierarchy(child, depth: depth + 1) }
    }

    // MARK: - Date wheel

    private func updateDateCircle(now: Date) {
        guard let ent = ws.dateCircle else { return }
        let day = Calendar.current.component(.day, from: now)
        guard day != ws.lastDay else { return }

        let isFirstLoad = ws.lastDay == 0
        ws.lastDay = day

        // Day 1 = 0°, day 2 = 360/31°, …, day N = (N-1)*(360/31)°
        let angle = Float(day - 1) * (2 * .pi / 31)
        let rotation = simd_quatf(angle: angle, axis: handAxis)

        if isFirstLoad {
            ent.orientation = rotation
        } else {
            var target = ent.transform
            target.rotation = rotation
            ent.move(to: target, relativeTo: ent.parent, duration: 1.5, timingFunction: .easeInOut)
        }
    }

    // MARK: - Hand ticking

    private func tickHands(on watch: Entity, now: Date) {
        // Resolve hand references once on the first call; cache them in WatchState.
        // Avoids a recursive entity-tree search on every frame (was the largest CPU cost).
        if !ws.handsResolved {
            ws.handsResolved = true
            ws.secondHand = resolveHand(named: "SecondHand", keyword: "second", in: watch)
            ws.minuteHand = resolveHand(named: "MinuteHand", keyword: "minute", in: watch)
            ws.hourHand   = resolveHand(named: "HourHand",   keyword: "hour",   in: watch)
            ws.gmtHand    = resolveHand(named: "GMTHand",    keyword: "gmt",    in: watch)
            if !ws.diagPrinted && ws.secondHand == nil && ws.minuteHand == nil && ws.hourHand == nil {
                ws.diagPrinted = true
                print("WatchView ▸ ⚠️ No hand entities found! Full entity list:")
                collectNames(watch).sorted().forEach { print("  •", $0) }
                print("WatchView ▸ Update hand name strings above to match these names.")
            }
        }

        let c = Calendar.current.dateComponents(
            [.hour, .minute, .second, .nanosecond], from: now
        )
        let h24 = Float(c.hour ?? 0)
        let h = h24.truncatingRemainder(dividingBy: 12)
        let m = Float( c.minute ?? 0)
        // Sub-second resolution → smooth sweep (automatic-movement feel)
        let s = Float(c.second ?? 0) + Float(c.nanosecond ?? 0) / 1_000_000_000.0

        let secAngle  = (s / 60.0) * .pi * 2
        let minAngle  = ((m + s / 60) / 60.0) * .pi * 2
        let hourAngle = ((h + m / 60) / 12.0) * .pi * 2
        // 24-hour GMT hand — one full rotation per day, geared at half the hour hand's rate.
        let gmtAngle  = ((h24 + m / 60 + s / 3600) / 24.0) * .pi * 2

        ws.secondHand?.transform.rotation = simd_quatf(angle: secAngle,  axis: handAxis)
        ws.minuteHand?.transform.rotation = simd_quatf(angle: minAngle,  axis: handAxis)
        ws.hourHand?.transform.rotation   = simd_quatf(angle: hourAngle, axis: handAxis)
        ws.gmtHand?.transform.rotation    = simd_quatf(angle: gmtAngle,  axis: handAxis)
    }

    /// Tries the exact USD prim name first, then a case-insensitive keyword depth-first search.
    private func resolveHand(named exactName: String, keyword: String, in root: Entity) -> Entity? {
        if let hand = root.findEntity(named: exactName) { return hand }
        return findByKeyword(keyword, in: root)
    }

    /// Depth-first search for any entity whose name contains `keyword` (case-insensitive).
    private func findByKeyword(_ keyword: String, in entity: Entity) -> Entity? {
        if entity.name.lowercased().contains(keyword) { return entity }
        for child in entity.children {
            if let found = findByKeyword(keyword, in: child) { return found }
        }
        return nil
    }

    /// Collects every entity name in the hierarchy (for diagnostics).
    private func collectNames(_ entity: Entity) -> [String] {
        var names = [entity.name]
        for child in entity.children { names += collectNames(child) }
        return names
    }
}
