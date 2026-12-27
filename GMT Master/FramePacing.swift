import Foundation

/// Chooses a frame rate that divides evenly into the display's, so that every frame stays up equally long.
/// If the Mac can't keep up, it settles for a slower even rate rather than an uneven fast one.
struct FramePacing {
    /// About how many frames a second to draw.
    var target = 60.0
    /// The display's refresh rate.
    private(set) var refreshRate = 60.0
    private var slowdown = 0
    private var slowSeconds = 0
    private var drawn = 0
    private var elapsed = 0.0

    init(target: Double) { self.target = target }

    private static let slowest = 20.0

    var rate: Double { rate(slowdown: slowdown) }

    private func rate(slowdown: Int) -> Double {
        let refreshes = max(1, (refreshRate / target - 0.5).rounded(.up)) + Double(slowdown)
        return refreshRate / refreshes
    }

    /// Some virtual displays don't report a rate.
    mutating func setRefreshRate(_ rate: Int) {
        let rate = rate > 0 ? Double(rate) : 60
        guard rate != refreshRate else { return }
        refreshRate = rate
        restart()
    }

    mutating func restart() {
        slowdown = 0
        slowSeconds = 0
        drawn = 0
        elapsed = 0
    }

    mutating func frameDrawn() { drawn += 1 }

    /// Call as each frame comes due. After three seconds in a row with a tenth of the frames missing, slows down.
    mutating func advance(by delta: Double) {
        elapsed += delta
        guard elapsed >= 1 else { return }
        slowSeconds = Double(drawn) < elapsed * rate * 0.9 ? slowSeconds + 1 : 0
        drawn = 0
        elapsed = 0
        if slowSeconds >= 3 {
            slowSeconds = 0
            if rate(slowdown: slowdown + 1) >= Self.slowest { slowdown += 1 }
        }
    }
}
