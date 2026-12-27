import AppKit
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
    static let shared = Stage(displayCount: { NSScreen.screens.count })

    /// Whether everything begins again when a display joins, as when the screen saver starts while System Settings
    /// is showing its preview. Otherwise a display that joins late takes its part at the next shot.
    var restartsWhenJoined = false

    /// How many displays to expect.
    private let displayCount: () -> Int
    private let performers = NSHashTable<AnyObject>.weakObjects()
    /// The moment, on the display links' clock, at which the timeline began, less any pauses since.
    private var origin: CFTimeInterval = 0
    private var firstTimestamp: CFTimeInterval = 0
    private var latest: CFTimeInterval?
    /// The displays the parts are shared out between, from the left.
    private var displays: [CGPoint] = []
    private var castShot: Int?
    /// Where on the timeline to begin.
    private var beginning = 0.0

    /// The system opens every window on the main display and moves each to its own about half a second later.
    /// The opening waits in the dark for them, but not for ever: the screen saver may be on one display only.
    private static let longestWait = 1.5
    /// A display that turns up even later, but within this time, makes the opening start again.
    private static let opening = 10.0
    /// When the lights are up and the clock is showing.
    private static let lit = 4.4

    init(displayCount: @escaping () -> Int = { 1 }) { self.displayCount = displayCount }

    /// Call as a view starts. The timeline begins again when a new one starts on an empty stage.
    /// - Parameter skippingOpening: whether to begin with the lights up, if it does begin again.
    func join(_ performer: Performer, skippingOpening: Bool = false) {
        if restartsWhenJoined || (!performers.contains(performer) && origins.isEmpty) {
            latest = nil
            beginning = skippingOpening ? Self.lit : 0
        }
        performers.add(performer)
    }

    /// Where the views that are running are now.
    private var origins: Set<CGPoint> {
        Set(performers.allObjects.compactMap { ($0 as? Performer)?.displayOrigin })
    }

    /// Seconds into the timeline at a display link's timestamp.
    /// A stall, or a sleep, pauses the choreography instead of skipping ahead.
    func elapsed(at timestamp: CFTimeInterval) -> Double {
        if let latest {
            let gap = timestamp - latest
            if gap > 0.1 { origin += gap - 0.1 }
            self.latest = max(latest, timestamp)
        } else {
            begin(at: timestamp)
            firstTimestamp = timestamp
            latest = timestamp
            displays = []
        }
        let elapsed = max(0, timestamp - origin)
        guard elapsed < Self.opening else { return elapsed }

        let origins = origins
        let isWaiting = beginning == 0 && origins.count < displayCount() && timestamp - firstTimestamp < Self.longestWait
        if isWaiting || !origins.isSubset(of: displays) {
            begin(at: timestamp)
            return beginning
        }
        return elapsed
    }

    private func begin(at timestamp: CFTimeInterval) {
        origin = timestamp - beginning
        castShot = nil
    }

    func role(of performer: Performer, at elapsed: Double, showsClock: Bool) -> Role {
        let shot = Int(elapsed / Choreography.shotDuration)
        // The parts change only in the dark between shots, unless a display has gone and taken its part with it.
        let current = origins
        if castShot != shot || !current.isSuperset(of: displays) {
            castShot = shot
            let origins = current.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
            if origins != displays {
                displays = origins
                let places = origins.map { "\(Int($0.x)),\(Int($0.y))" }.joined(separator: " ")
                Logger.saver.notice("Displays: \(places, privacy: .public) of \(self.displayCount())")
            }
        }
        guard let place = performer.displayOrigin, let position = displays.firstIndex(of: place) else {
            return Casting.role(position: 0, of: 1, shot: shot, showsClock: showsClock)
        }
        return Casting.role(position: position, of: displays.count, shot: shot, showsClock: showsClock)
    }
}
