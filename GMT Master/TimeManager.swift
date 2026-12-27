import Foundation
import Observation
import SwiftUI

@Observable
final class TimeManager {
    private(set) var displayTime: String = ""

    var isWatchOnRight: Bool = false

    // Horizontal position as a fraction of screen width.
    var watchXFraction: Double = -1.0/6.0

    // 0 = invisible, 1 = fully visible
    var watchOpacity: Double = 0.0

    // Digital clock fade
    var clockOpacity: Double = 0.0

    // Wall-clock timestamp when the current fade-in began; WatchView drives yaw from this.
    private(set) var watchYawStart: Date = .distantPast

    private var clockTimer: Timer?

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    // Exposed so WatchView can match the yaw animation duration exactly.
    let slideInDuration: Double = 2.0
    private let fadeOutDuration: Double = 0.7
    private let holdDuration:    Double = 60.0

    init() {
        tick()
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(clockTimer!, forMode: .common)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            withAnimation(.easeOut(duration: 0.5)) { self.clockOpacity = 1.0 }
            self.beginFadeIn(onRight: false)
        }
    }

    deinit { clockTimer?.invalidate() }

    private func tick() {
        displayTime = Self.formatter.string(from: Date())
    }

    // MARK: - Animation cycle

    /// Fade the watch in at its resting position on the given side.
    private func beginFadeIn(onRight: Bool) {
        isWatchOnRight = onRight
        watchXFraction = onRight ?  1.0/6.0 : -1.0/6.0   // place at final position immediately
        watchOpacity   = 0.0
        watchYawStart  = Date()                            // yaw rotates 0 → target in WatchView

        withAnimation(.easeOut(duration: slideInDuration)) {
            watchOpacity = 1.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + slideInDuration + holdDuration) { [weak self] in
            self?.beginFadeOut(nextOnRight: !onRight)
        }
    }

    /// Fade everything to black, then kick off the next fade-in on the opposite side.
    private func beginFadeOut(nextOnRight: Bool) {
        withAnimation(.easeOut(duration: fadeOutDuration)) {
            watchOpacity = 0.0
            clockOpacity = 0.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + fadeOutDuration) { [weak self] in
            guard let self else { return }

            withAnimation(.easeOut(duration: 0.4)) {
                self.clockOpacity = 1.0
            }
            beginFadeIn(onRight: nextOnRight)
        }
    }
}
