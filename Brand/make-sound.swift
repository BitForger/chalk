// Makes the "Knock" rest sound: two soft, warm knocks on wood, the second a little higher. Run from the repository root:
//     swift Brand/make-sound.swift
import Foundation

let rate = 44_100.0
var samples = [Double](repeating: 0, count: Int(rate * 0.9))

/// Mostly one low tone, like a wooden bar hit with a felt mallet. The higher ones only color its first moment.
let tones: [(multiple: Double, level: Double, decay: Double)] = [(1, 1.0, 0.13), (2, 0.12, 0.07), (3.9, 0.10, 0.03)]

func knock(at start: Double, frequency: Double, level: Double) {
    let first = Int(start * rate)
    for index in first..<samples.count {
        let time = Double(index - first) / rate
        // A rounded start. A sudden one is heard as a click.
        let attack = time < 0.008 ? 0.5 - 0.5 * cos(.pi * time / 0.008) : 1
        for tone in tones {
            samples[index] += level * attack * tone.level * exp(-time / tone.decay)
                * sin(2 * .pi * frequency * tone.multiple * time)
        }
    }
}

knock(at: 0.00, frequency: 392, level: 0.85)
knock(at: 0.20, frequency: 523, level: 1.00)

let peak = samples.map(abs).max()!
let fade = 0.15 * rate
let pcm = samples.enumerated().map { index, value in
    Int16(value / peak * 0.7 * min(Double(samples.count - 1 - index) / fade, 1) * 32_767)
}

var file = Data()
func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) } }
file.append(contentsOf: "RIFF".utf8); append(UInt32(36 + pcm.count * 2))
file.append(contentsOf: "WAVEfmt ".utf8); append(UInt32(16))
append(UInt16(1)); append(UInt16(1)) // PCM, one channel
append(UInt32(rate)); append(UInt32(rate) * 2); append(UInt16(2)); append(UInt16(16))
file.append(contentsOf: "data".utf8); append(UInt32(pcm.count * 2))
pcm.forEach { append($0) }
try file.write(to: URL(fileURLWithPath: "Chalk/Services/RestTimer/RestKnock.wav"))
