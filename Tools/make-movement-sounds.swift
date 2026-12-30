#!/usr/bin/env swift
// Makes the sounds of the movement from nothing but arithmetic: its beat, winding by the crown and by the rotor, the crown
// going from one position to the next, and the date jumping.
//
// Usage: swift Tools/make-movement-sounds.swift
//
// Writes  GMT Master App/Movement ….caf, for the app
//         Website/sounds/movement-….wav, the same for the website
//
// Each is a few small parts of steel striking each other: short bursts of tones that fade within milliseconds, the higher
// ones sooner. A watch's beat is three such strokes within a hundredth of a second. The balance's pin unlocks the lever, a
// tooth pushes the lever on, and the next tooth drops onto the other pallet, which is the loudest. No recording is used,
// and none was measured: the pitches and times are typical ones, chosen by the author.
import AVFoundation

let rate = 48_000.0

struct Generator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// One part striking another.
struct Stroke {
    /// Milliseconds from the start.
    var at: Double
    var strength: Double
    /// Of its tones, in Hz.
    var pitches: ClosedRange<Double>
    /// Milliseconds in which the lowest of them fades to a third.
    var ring: Double
}

/// - peak: how loud it is, 1 being as loud as can be.
struct Sound {
    var name: String
    var peak: Double
    var length: Double
    var strokes: [Stroke]
    /// How many that sound a little different.
    var count = 1
}

let sounds = [
    Sound(name: "Beat", peak: 0.10, length: 28, strokes: [
        Stroke(at: 0, strength: 0.35, pitches: 4_200...11_000, ring: 0.9),
        Stroke(at: 2.6, strength: 0.5, pitches: 3_400...9_500, ring: 1.2),
        Stroke(at: 6.8, strength: 1, pitches: 2_600...9_000, ring: 1.9),
    ], count: 4),
    Sound(name: "Winding", peak: 0.30, length: 36, strokes: [
        Stroke(at: 0, strength: 0.45, pitches: 3_000...9_000, ring: 1.1),
        Stroke(at: 2.2, strength: 1, pitches: 1_700...7_000, ring: 2.4),
    ], count: 4),
    Sound(name: "Rotor", peak: 0.07, length: 24, strokes: [
        Stroke(at: 0, strength: 1, pitches: 3_800...10_000, ring: 1.0),
        Stroke(at: 1.4, strength: 0.4, pitches: 2_200...6_000, ring: 1.6),
    ], count: 4),
    Sound(name: "Crown", peak: 0.36, length: 60, strokes: [
        Stroke(at: 0, strength: 0.5, pitches: 2_400...7_500, ring: 1.6),
        Stroke(at: 5.5, strength: 1, pitches: 1_100...5_200, ring: 4.2),
    ], count: 2),
    Sound(name: "Date", peak: 0.40, length: 70, strokes: [
        Stroke(at: 0, strength: 0.4, pitches: 2_800...8_000, ring: 1.3),
        Stroke(at: 7.5, strength: 1, pitches: 1_300...6_500, ring: 3.6),
        Stroke(at: 13, strength: 0.35, pitches: 1_300...6_500, ring: 2.4),
    ], count: 2),
]

func samples(of sound: Sound, seed: UInt64) -> [Double] {
    var chance = Generator(state: seed)
    let length = Int(sound.length / 1_000 * rate)
    var samples = [Double](repeating: 0, count: length)
    for stroke in sound.strokes {
        // No two are quite the same.
        let start = (0.5 + stroke.at + Double.random(in: -0.15...0.15, using: &chance)) / 1_000 * rate
        let strength = stroke.strength * pow(10, Double.random(in: -1.2...1.2, using: &chance) / 20)
        let low = stroke.pitches.lowerBound, octaves = log2(stroke.pitches.upperBound / low)
        let tones = 22
        for tone in 0..<tones {
            let pitch = low * pow(2, octaves * (Double(tone) + Double.random(in: 0...1, using: &chance)) / Double(tones))
            let phase = Double.random(in: 0...2 * .pi, using: &chance)
            let loudness = strength * pow(low / pitch, 0.5) * Double.random(in: 0.4...1, using: &chance)
            // Steel loses its high tones first.
            let fade = stroke.ring / 1_000 * rate * pow(low / pitch, 0.8)
            for sample in max(0, Int(start.rounded(.up)))..<length {
                let time = Double(sample) - start
                // It takes a moment to begin, or it would be a crackle.
                samples[sample] += loudness * (1 - exp(-time / 4)) * exp(-time / fade) * sin(2 * .pi * pitch * time / rate + phase)
            }
        }
    }
    let peak = samples.map(abs).max()!
    return samples.enumerated().map { $1 / peak * sound.peak * min(1, Double(length - $0) / 240) }
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
for (kind, sound) in sounds.enumerated() {
    for number in 1...sound.count {
        let samples = samples(of: sound, seed: UInt64(1_000 * (kind + 1) + number))
        for file in ["GMT Master App/Movement \(sound.name) \(number).caf", "Website/sounds/movement-\(sound.name.lowercased())-\(number).wav"] {
            let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true)!
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
            buffer.frameLength = buffer.frameCapacity
            for (index, value) in samples.enumerated() { buffer.int16ChannelData![0][index] = Int16((value * 32_767).rounded()) }
            let output = try AVAudioFile(forWriting: root.appending(path: file), settings: format.settings,
                                         commonFormat: .pcmFormatInt16, interleaved: true)
            try output.write(from: buffer)
        }
    }
}
