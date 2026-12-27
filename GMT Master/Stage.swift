import Foundation
import OSLog

/// What one display shows.
enum Content: Equatable {
    case watchAndClock, watch, clock
}

/// One display's part in the current shot.
struct Role: Equatable {
    var content = Content.watchAndClock
    /// How many shots this display is ahead, so that two watches never do the same.
    var shotOffset = 0
}

/// Shares out the watch and the clock between displays. Each display keeps its part for a turn, then they swap.
enum Casting {
    static let shotsPerTurn = 2

    /// - Parameters:
    ///   - position: the display's place among all of them, from the left.
    ///   - shot: how many shots have been shown before this one.
    static func role(position: Int, of displays: Int, shot: Int, showsClock: Bool) -> Role {
        guard displays > 1 else { return Role(content: showsClock ? .watchAndClock : .watch) }
        guard showsClock else { return Role(content: .watch, shotOffset: position) }
        let turn = shot / shotsPerTurn
        return Role(content: (position + turn).isMultiple(of: 2) ? .watch : .clock, shotOffset: position / 2)
    }
}

/// A view that takes part, one to a display.
@MainActor
protocol Performer: AnyObject {
    /// Where its display is on the desktop; nil while it isn't running or has no window.
    var displayOrigin: CGPoint? { get }
}

/// Keeps every display on the same timeline.
@MainActor
final class Stage {
    static let shared = Stage()

    private let performers = NSHashTable<AnyObject>.weakObjects()
    /// The moment, on the display links' clock, at which the timeline began, less any pauses since.
    private var origin: CFTimeInterval = 0
    private var latest: CFTimeInterval?
    private var displays: [CGPoint] = []
    private var castShot: Int?

    /// Call as a view starts. The timeline begins again when a new one starts on an empty stage.
    func join(_ performer: Performer) {
        guard !performers.contains(performer) else { return }
        if !performers.allObjects.contains(where: { ($0 as? Performer)?.displayOrigin != nil }) {
            latest = nil
            castShot = nil
        }
        performers.add(performer)
    }

    /// Seconds into the timeline at a display link's timestamp.
    /// A stall, or a sleep, pauses the choreography instead of skipping ahead.
    func elapsed(at timestamp: CFTimeInterval) -> Double {
        if let latest {
            let gap = timestamp - latest
            if gap > 0.1 { origin += gap - 0.1 }
            self.latest = max(latest, timestamp)
        } else {
            origin = timestamp
            latest = timestamp
        }
        return max(0, timestamp - origin)
    }

    func role(of performer: Performer, at elapsed: Double, showsClock: Bool) -> Role {
        let shot = Int(elapsed / Choreography.shotDuration)
        // Displays come and go, but the parts change only in the dark between shots.
        if castShot != shot || elapsed - Double(shot) * Choreography.shotDuration < 0.3 {
            castShot = shot
            let origins = Set(performers.allObjects.compactMap { ($0 as? Performer)?.displayOrigin })
                .sorted { ($0.x, $0.y) < ($1.x, $1.y) }
            if origins != displays {
                displays = origins
                Logger.saver.notice("Displays: \(origins.map { "\(Int($0.x)),\(Int($0.y))" }.joined(separator: " "), privacy: .public)")
            }
        }
        guard let place = performer.displayOrigin, let position = displays.firstIndex(of: place) else {
            return Casting.role(position: 0, of: 1, shot: shot, showsClock: showsClock)
        }
        return Casting.role(position: position, of: displays.count, shot: shot, showsClock: showsClock)
    }
}
