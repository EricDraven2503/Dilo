import Foundation

/// One pair of signed extrema for each 6 ms of audio. Only these extrema are retained.
struct AudioPeak: Equatable, Sendable {
    var low: Float = 0
    var high: Float = 0
}

final class AudioHistory: @unchecked Sendable {
    static let count = 176
    private let lock = NSLock()
    private var history = Array(repeating: AudioPeak(), count: count)
    private var cursor = 0
    private var peak = AudioPeak()
    private var pending = 0
    private var sampleRate = 0.0

    func append(_ samples: UnsafePointer<Float>, count: Int, stride: Int, rate: Double) {
        guard count > 0, stride > 0, rate.isFinite, rate > 0, lock.try() else { return }
        defer { lock.unlock() }
        if rate != sampleRate {
            sampleRate = rate
            peak = AudioPeak()
            pending = 0
        }
        let framesPerPeak = max(1, Int((rate * 0.006).rounded()))
        for index in 0..<count {
            let sample = samples[index * stride]
            if sample.isFinite {
                peak.low = min(peak.low, max(-1, sample))
                peak.high = max(peak.high, min(1, sample))
            }
            pending += 1
            if pending == framesPerPeak {
                history[cursor] = peak
                cursor = (cursor + 1) % Self.count
                pending = 0
                peak = AudioPeak()
            }
        }
    }

    func read() -> [AudioPeak] {
        lock.lock()
        defer { lock.unlock() }
        return Array(history[cursor...]) + Array(history[..<cursor])
    }
}
