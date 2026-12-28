import Foundation
import Observation

/// The time the watch and the clock show: this Mac's, or that of a time server someone chose.
///
/// Every view of the process shares one. It asks the server only while something is being drawn, as `date` is what
/// notices that it's time to ask again.
@MainActor
@Observable
final class ExactTime {
    static let shared = ExactTime()

    enum Status { case off, checking, answered, unanswered }
    private(set) var status = Status.off

    /// As typed: a name or an address, with a port if it isn't 123. Empty for this Mac's clock.
    var server = "" {
        didSet {
            guard server != oldValue else { return }
            checking?.cancel()
            checking = nil
            follow(nil)
            failures = 0
            status = server.isEmpty ? .off : .checking
            // Not at every letter.
            nextCheck = Self.uptime + (isFirst ? 0 : 1)
            isFirst = false
        }
    }

    @ObservationIgnored private var isFirst = true
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var nextCheck = 0.0
    @ObservationIgnored private var failures = 0
    /// When the server last answered.
    @ObservationIgnored private var lastAnswer = 0.0
    /// The server's time less `uptime`; nil to follow this Mac's clock.
    @ObservationIgnored private var offset: Double?
    /// How far what is shown was from where it should be, and when. That goes away smoothly.
    @ObservationIgnored private var error = 0.0
    @ObservationIgnored private var errorTime = 0.0

    /// Often enough for a clock that is off by a few seconds a day to stay within some hundredths.
    private static let interval = 600.0
    /// After that long without an answer, this Mac's clock is the better one.
    private static let patience = 86_400.0

    /// Seconds that go on evenly, also while the Mac sleeps, and don't jump when its clock is set.
    nonisolated static var uptime: Double {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    /// The time in `ahead` seconds, when a frame will be on the screen.
    func date(ahead: Double = 0) -> Date {
        let uptime = Self.uptime
        if !server.isEmpty, checking == nil, uptime >= nextCheck { check() }
        return goal(at: uptime).addingTimeInterval(ahead + remainingError(at: uptime))
    }

    private func goal(at uptime: Double) -> Date {
        offset.map { Date(timeIntervalSince1970: uptime + $0) } ?? Date()
    }

    private func remainingError(at uptime: Double) -> Double {
        guard error != 0 else { return 0 }
        let left = error * exp(-4 * (uptime - errorTime))
        if abs(left) < 0.0005 { error = 0 }
        return left
    }

    /// Moves over to another clock without a jump.
    private func follow(_ newOffset: Double?) {
        let uptime = Self.uptime
        let shown = goal(at: uptime).addingTimeInterval(remainingError(at: uptime))
        offset = newOffset
        error = shown.timeIntervalSince(goal(at: uptime))
        errorTime = uptime
    }

    private func check() {
        let server = server
        checking = Task { [weak self] in
            var best: TimeServer.Answer?
            do {
                guard let server = TimeServer(server) else { throw TimeServer.Failure.badAddress }
                for try await answer in server.answers() {
                    guard !Task.isCancelled, let self else { return }
                    // The quicker an answer, the less there is to be wrong about it.
                    guard answer.roundTrip < best?.roundTrip ?? .infinity else { continue }
                    best = answer
                    // The first time, any answer is better than none. After that, only the best.
                    if status != .answered || offset == nil { follow(answer.offset) }
                }
            } catch {}
            guard !Task.isCancelled, let self else { return }
            finish(with: best)
        }
    }

    private func finish(with best: TimeServer.Answer?) {
        checking = nil
        let uptime = Self.uptime
        if let best {
            follow(best.offset)
            failures = 0
            lastAnswer = uptime
            nextCheck = uptime + Self.interval
            status = .answered
        } else {
            failures += 1
            nextCheck = uptime + min(60 * pow(2, Double(min(failures, 10) - 1)), Self.interval)
            if offset == nil || uptime - lastAnswer > Self.patience {
                follow(nil)
                status = .unanswered
            }
        }
    }
}
