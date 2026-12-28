import AudioToolbox
import OSLog
import QuartzCore

/// The click of the bezel, made by Tools/make-bezel-sound.swift to sound like a real one.
///
/// It's a system sound, as those of buttons are: it costs nothing between clicks, and is silent for people who turned
/// off user interface sound effects in System Settings.
@MainActor
final class BezelSound {
    static let shared = BezelSound()

    /// Four different clicks, as no two sound the same.
    private let clicks: [SystemSoundID]
    private var next = 0
    private var lastTime: CFTimeInterval = 0
    /// Two displays may turn the same bezel, which is still only one click. It's also as fast as they can be told apart.
    private static let shortestGap = 0.04

    private init() {
        let bundle = Bundle(for: BezelSound.self)
        clicks = (1...4).compactMap { number in
            guard let url = bundle.resource("Bezel Click \(number)", withExtension: "caf") else { return nil }
            var sound: SystemSoundID = 0
            let status = AudioServicesCreateSystemSoundID(url as CFURL, &sound)
            return status == kAudioServicesNoError ? sound : nil
        }
        if clicks.count < 4 { Logger.saver.error("Only \(self.clicks.count) of the bezel's clicks can be played") }
    }

    func play() {
        let now = CACurrentMediaTime()
        guard !clicks.isEmpty, now - lastTime >= Self.shortestGap else { return }
        lastTime = now
        AudioServicesPlaySystemSoundWithCompletion(clicks[next], nil)
        next = (next + 1) % clicks.count
    }
}

/// Notices when the bezel, as it's drawn, goes from one of its 24 clicks to the next.
struct BezelClicks {
    private static let click = 2 * Double.pi / 24
    /// In clicks: where it was in the last frame, and the click it's in.
    private var last: Double?
    private var rest = 0.0

    /// - Parameter angle: where the bezel is in this frame, in radians.
    /// - Returns: whether it clicked since the last one.
    mutating func hasClicked(at angle: Double) -> Bool {
        let place = angle / Self.click
        defer { last = place }
        // Further than that in one frame, it was put there, in the dark between two shots.
        guard let last, abs(place - last) <= 6 else {
            rest = place
            return false
        }
        // Where it stands still is a click, also between two hours, for a time zone half an hour off.
        if place == last { rest = place }
        let travel = (place - rest).rounded()
        rest += travel
        return travel != 0
    }
}
