import AVFAudio
import OSLog
import QuartzCore

/// The sounds of the movement, made by Tools/make-movement-sounds.swift.
///
/// Unlike the bezel's click these keep a beat, so each is given its exact moment.
@MainActor
final class MovementSound {
    enum Kind: String, CaseIterable {
        case beat = "Beat", winding = "Winding", rotor = "Rotor", crown = "Crown", date = "Date"

        /// The shortest time between two, in seconds.
        fileprivate var gap: Double {
            switch self {
            case .beat: 0.06
            case .winding: 0.03
            case .rotor: 0.025
            case .crown, .date: 0.05
            }
        }
    }

    private let player = MovementPlayer()
    private var last: [Kind: CFTimeInterval] = [:]

    /// - Parameter time: when, on the display link's clock.
    func play(_ kind: Kind, at time: CFTimeInterval) {
        guard time - last[kind, default: 0] >= kind.gap else { return }
        last[kind] = time
        player.perform { $0.play(kind, at: time) }
    }

    /// Silent, it costs nothing.
    func stop() { player.perform { $0.stop() } }
}

/// Away from the main thread, as starting to play takes longer than a frame.
private actor MovementPlayer {
    private struct Voice {
        let node = AVAudioPlayerNode()
        /// A few versions, as no two sound the same.
        var sounds: [AVAudioPCMBuffer]
        var next = 0
    }

    private nonisolated let queue = DispatchSerialQueue(label: "Movement Sound", qos: .userInteractive)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let engine = AVAudioEngine()
    private var voices: [MovementSound.Kind: Voice] = [:]
    /// Without a device to play on, it's tried again only now and then.
    private var silentUntil: CFTimeInterval = 0

    /// In the order in which they're asked for.
    nonisolated func perform(_ action: @escaping @Sendable (isolated MovementPlayer) -> Void) {
        queue.async { self.assumeIsolated(action) }
    }

    func play(_ kind: MovementSound.Kind, at time: CFTimeInterval) {
        // Too late, it would only be out of step.
        guard start(), CACurrentMediaTime() < time + 0.02, var voice = voices[kind] else { return }
        voice.node.scheduleBuffer(voice.sounds[voice.next], at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: time)))
        voice.next = (voice.next + 1) % voice.sounds.count
        voices[kind] = voice
    }

    func stop() {
        guard engine.isRunning else { return }
        for voice in voices.values { voice.node.stop() }
        engine.stop()
    }

    /// The engine also stops by itself, when the sound goes to another device.
    private func start() -> Bool {
        if !engine.isRunning {
            guard CACurrentMediaTime() >= silentUntil else { return false }
            if voices.isEmpty { load() }
            do {
                try engine.start()
            } catch {
                silentUntil = CACurrentMediaTime() + 5
                Logger.saver.error("Couldn't play a sound: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        for voice in voices.values where !voice.node.isPlaying { voice.node.play() }
        return true
    }

    private func load() {
        for kind in MovementSound.Kind.allCases {
            let sounds = (1...4).compactMap { number in
                Bundle.main.url(forResource: "Movement \(kind.rawValue) \(number)", withExtension: "caf").flatMap(Self.read)
            }
            guard let format = sounds.first?.format else {
                Logger.saver.error("The movement's sound \(kind.rawValue, privacy: .public) is missing")
                continue
            }
            let voice = Voice(sounds: sounds)
            engine.attach(voice.node)
            engine.connect(voice.node, to: engine.mainMixerNode, format: format)
            voices[kind] = voice
        }
    }

    private static func read(_ url: URL) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil else { return nil }
        return buffer
    }
}
