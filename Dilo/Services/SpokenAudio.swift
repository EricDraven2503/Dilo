#if canImport(AVFoundation)
import AVFoundation

/// The synthesizer may already have delivered the entire sentence by the time the
/// learner taps the tortoise. Change the tempo downstream of the queued buffers.
@MainActor
final class SpeechOutput {
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    private let tempo = AVAudioUnitTimePitch()
    var speed: PlaybackSpeed {
        didSet { tempo.rate = speed.rawValue }
    }

    init(speed: PlaybackSpeed) { self.speed = speed }

    func connect(format: AVAudioFormat) {
        engine.attach(player)
        engine.attach(tempo)
        engine.connect(player, to: tempo, format: format)
        engine.connect(tempo, to: engine.mainMixerNode, format: format)
        tempo.pitch = 0
        tempo.rate = speed.rawValue
    }
}
#endif

#if os(iOS)
extension AudioHistory {
    // Input and main mixer nodes supply floating point PCM.
    func receive(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        append(UnsafePointer(data), count: Int(buffer.frameLength),
               stride: buffer.stride, rate: buffer.format.sampleRate)
    }
}

/// A synthesizer can recycle its output buffers. Copy the mono voice into the
/// player's standard float format before leaving the synthesis callback.
private enum SpeechChunk: @unchecked Sendable {
    case audio(AVAudioPCMBuffer), end, failure

    init(_ raw: AVAudioBuffer) {
        guard let pcm = raw as? AVAudioPCMBuffer else { self = .failure; return }
        guard pcm.frameLength > 0 else { self = .end; return }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: pcm.format.sampleRate, channels: 1),
              let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: pcm.frameLength),
              let out = copy.floatChannelData?[0] else { self = .failure; return }
        copy.frameLength = pcm.frameLength
        let length = Int(pcm.frameLength), step = pcm.stride
        if let data = pcm.floatChannelData?[0] {
            for i in 0..<length { out[i] = data[i * step] }
        } else if let data = pcm.int16ChannelData?[0] {
            for i in 0..<length { out[i] = Float(data[i * step]) / 32768 }
        } else if let data = pcm.int32ChannelData?[0] {
            for i in 0..<length { out[i] = Float(data[i * step]) / 2147483648 }
        } else {
            self = .failure
            return
        }
        self = .audio(copy)
    }
}

@MainActor
final class SpokenAudio {
    private let synthesizer = AVSpeechSynthesizer()
    let output: SpeechOutput
    private let history: AudioHistory
    private var pending = 0
    private var ended = false
    private var active = false
    private var tapped = false
    private var sampleRate = 0.0
    private var finished: ((Bool) -> Void)?

    init(history: AudioHistory, speed: PlaybackSpeed) {
        self.history = history
        output = SpeechOutput(speed: speed)
    }

    func start(_ utterance: AVSpeechUtterance, finished: @escaping (Bool) -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
        active = true
        self.finished = finished
        synthesizer.write(utterance, toBufferCallback: makeCallback())
    }

    // Create callbacks outside the main actor. Only immutable PCM copies are queued.
    private nonisolated func makeCallback() -> @Sendable (AVAudioBuffer) -> Void {
        { [weak self] buffer in
            let chunk = SpeechChunk(buffer)
            DispatchQueue.main.async { [weak self] in self?.consume(chunk) }
        }
    }

    private nonisolated func tap(_ mixer: AVAudioMixerNode, into peaks: AudioHistory) {
        mixer.installTap(onBus: 0, bufferSize: 1024, format: nil) { pcm, _ in
            peaks.receive(pcm)
        }
    }

    private func consume(_ chunk: SpeechChunk) {
        guard active, !ended else { return }
        switch chunk {
        case .failure: finish(false)
        case .end:
            ended = true
            if pending == 0 { finish(tapped) }
        case .audio(let buffer):
            if !tapped {
                output.connect(format: buffer.format)
                sampleRate = buffer.format.sampleRate
                tap(output.engine.mainMixerNode, into: history)
                tapped = true
                output.engine.prepare()
                do { try output.engine.start() } catch { finish(false); return }
            }
            guard buffer.format.sampleRate == sampleRate else { finish(false); return }
            pending += 1
            let player = output.player
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async { [weak self] in self?.played() }
            }
            if !player.isPlaying { player.play() }
        }
    }

    private func played() {
        guard active else { return }
        pending -= 1
        if ended && pending == 0 { finish(true) }
    }

    private func finish(_ success: Bool) {
        let callback = finished
        stop()
        callback?(success)
    }

    func stop() {
        guard active else { return }
        active = false
        finished = nil
        synthesizer.stopSpeaking(at: .immediate)
        if tapped {
            output.player.stop()
            output.engine.stop()
            output.engine.mainMixerNode.removeTap(onBus: 0)
            tapped = false
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
#endif
