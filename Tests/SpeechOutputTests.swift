#if os(macOS)
import AVFoundation
import Foundation

/// Run on the macOS build host without a microphone, voices or a speaker.
/// Measure samples after the production tempo unit, not its configured rate.
@MainActor
enum SpeechOutputTests {
    static func run() throws {
        let normal = try duration(start: .normal)
        let slow = try duration(start: .slow)
        let changing = try duration(start: .normal, changeDuringPlayback: true)
        print("Speech output (s) · normal \(normal) · slow \(slow) · changed live \(changing)")
        // Allow for windowing, startup latency and rendering in whole blocks.
        precondition(abs(normal - 3) < 0.2)
        precondition(abs(slow - normal / 0.70) < 0.25, "The tortoise must slow the output")
        // Two seconds at 0.7x consume 1.4 seconds of the queued signal.
        precondition(abs(changing - normal - 0.6) < 0.22, "The queued signal must respond to both toggles")
    }

    private static func duration(start: PlaybackSpeed, changeDuringPlayback: Bool = false) throws -> Double {
        let sampleRate = 24_000
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1)!
        let source = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleRate * 4))!
        source.frameLength = source.frameCapacity
        let samples = source.floatChannelData![0]
        // Three seconds of test signal followed by silence to flush the effect.
        let step = 2 * Double.pi * 320 / Double(sampleRate)
        for i in 0..<Int(source.frameLength) {
            samples[i] = i < 3 * sampleRate ? Float(0.4 * sin(step * Double(i))) : 0
        }

        let output = SpeechOutput(speed: start)
        output.connect(format: format)
        let engine = output.engine
        let block: AVAudioFrameCount = 512
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: block)
        let rendered = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: block)!
        output.player.scheduleBuffer(source, completionHandler: nil)
        try engine.start()
        defer {
            output.player.stop()
            engine.stop()
        }
        output.player.play()
        var frames = 0, first = Int.max, last = 0, retries = 0
        while frames < 5 * sampleRate {
            if changeDuringPlayback {
                let speed: PlaybackSpeed = (sampleRate / 2 ..< 5 * sampleRate / 2).contains(frames) ? .slow : .normal
                if output.speed != speed { output.speed = speed }
            }
            switch try engine.renderOffline(block, to: rendered) {
            case .success:
                let count = Int(rendered.frameLength)
                precondition(count > 0)
                let signal = rendered.floatChannelData![0]
                for i in 0..<count where abs(signal[i]) > 0.03 {
                    first = min(first, frames + i)
                    last = frames + i
                }
                frames += count
            case .cannotDoInCurrentContext:
                retries += 1
                precondition(retries < 100)
            default:
                preconditionFailure("Could not render speech output offline")
            }
        }
        precondition(first < last, "Silent output")
        return Double(last - first + 1) / Double(sampleRate)
    }
}
#endif
