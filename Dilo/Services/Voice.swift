import AVFoundation
import Combine
import Speech

// AVAudioEngine calls its tap on a real-time audio thread, outside the main actor.
private final class InputPipe: @unchecked Sendable {
    let request = SFSpeechAudioBufferRecognitionRequest()
    func attach(_ node: AVAudioInputNode, format: AVAudioFormat, history: AudioHistory) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            history.receive(buffer)
            self?.request.append(buffer)
        }
    }
}

@MainActor
final class Voice: ObservableObject {
    enum Phase { case ready, permission, listening, finishing, speaking }
    @Published private(set) var phase = Phase.ready
    @Published private(set) var speakingPhraseID: UUID?
    @Published private(set) var partial = ""
    private(set) var listeningCode = ""
    private(set) var listeningForTranslation = false
    var recording: Bool { phase == .listening || phase == .finishing || phase == .permission }

    @Published private(set) var history = AudioHistory()
    private var playback: SpokenAudio?
    private(set) var speakingExplanation = false
    var playbackSpeed: PlaybackSpeed = .normal {
        didSet { if !speakingExplanation { playback?.output.speed = playbackSpeed } }
    }
    private var engine: AVAudioEngine?
    private var pipe: InputPipe?
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var requestID = UUID()
    private var onResult: ((Result<String, TutorIssue>) -> Void)?
    private var silenceTimer: Task<Void, Never>?
    private var durationTimer: Task<Void, Never>?

    func listen(in language: String, forTranslation: Bool, completion: @escaping (Result<String, TutorIssue>) -> Void) {
        cancel()
        listeningCode = language
        listeningForTranslation = forTranslation
        onResult = completion
        let ticket = requestID
        phase = .permission
        Task { [weak self] in
            let permission: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { value in continuation.resume(returning: value) }
            }
            guard let self, self.requestID == ticket else { return }
            guard permission == .authorized, await AVAudioApplication.requestRecordPermission() else {
                if self.requestID == ticket { self.resolve(.failure(.permissions)) }
                return
            }
            guard self.requestID == ticket else { return }
            do { try self.begin(language, ticket: ticket) }
            catch { self.resolve(.failure(.speech)) }
        }
    }

    private func begin(_ language: String, ticket: UUID) throws {
        let locales = SFSpeechRecognizer.supportedLocales()
        let candidates = Language.speechTags(for: language).compactMap { tag in
            locales.first { $0.identifier.replacingOccurrences(of: "_", with: "-").lowercased() == tag.lowercased() }
        }
        guard let recognizer = candidates.compactMap({ SFSpeechRecognizer(locale: $0) }).first(where: { $0.isAvailable }) else {
            throw TutorIssue.speech
        }
        self.recognizer = recognizer
        let engine = AVAudioEngine()
        self.engine = engine
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw TutorIssue.speech }
        let pipe = InputPipe()
        pipe.request.shouldReportPartialResults = true
        pipe.request.addsPunctuation = true
        pipe.request.taskHint = .dictation
        pipe.request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        pipe.attach(node, format: format, history: history)
        self.pipe = pipe
        recognition = recognizer.recognitionTask(with: pipe.request) { [weak self] result, error in
            let words = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, self.requestID == ticket else { return }
                if let words, !words.isEmpty {
                    self.partial = words
                    if self.phase == .listening { self.resetTimer(ticket: ticket, seconds: 2) }
                }
                if final || failed { self.finishResult() }
            }
        }
        engine.prepare()
        try engine.start()
        phase = .listening
        durationTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(45))
            guard !Task.isCancelled, self?.requestID == ticket else { return }
            self?.stopListening()
        }
    }

    private func resetTimer(ticket: UUID, seconds: Double) {
        silenceTimer?.cancel()
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.requestID == ticket else { return }
            if self.phase == .listening { self.stopListening() }
            else if self.phase == .finishing { self.finishResult() }
        }
    }
    func stopListening() {
        guard phase == .listening else { return }
        phase = .finishing
        durationTimer?.cancel()
        stopInput()
        resetTimer(ticket: requestID, seconds: 2.5)
    }
    private func stopInput() {
        guard let engine else { return }
        engine.stop()
        if pipe != nil { engine.inputNode.removeTap(onBus: 0) }
        pipe?.request.endAudio()
        self.engine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    private func finishResult() {
        let words = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        resolve(words.isEmpty ? .failure(.silence) : .success(words))
    }
    private func resolve(_ result: Result<String, TutorIssue>) {
        let action = onResult
        cancel()
        action?(result)
    }
    func cancel() {
        requestID = UUID()
        silenceTimer?.cancel()
        durationTimer?.cancel()
        onResult = nil
        listeningForTranslation = false
        stopInput()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        pipe = nil
        playback?.stop()
        playback = nil
        speakingExplanation = false
        speakingPhraseID = nil
        history = AudioHistory()
        phase = .ready
        partial = ""
    }

    @discardableResult func speak(_ line: Line, in language: Language, band: Band, speed: PlaybackSpeed,
                                  phraseID: UUID? = nil, onFailure: @escaping () -> Void) -> Bool {
        cancel()
        playbackSpeed = speed
        let parts = line.parts(in: language)
        guard let first = parts.first else { return false }
        speakingPhraseID = phraseID
        return play(first, band: band, explanation: parts.dropFirst().first, onFailure: onFailure)
    }

    // Resolve the second voice only when the example finishes. The listener may
    // turn slow playback on or off while the example is still playing.
    private func play(_ part: Line.Part, band: Band, explanation: Line.Part? = nil,
                      onFailure: @escaping () -> Void) -> Bool {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        guard let selected = Language.speechTags(for: part.code).compactMap({ tag in
            voices.first { $0.language.caseInsensitiveCompare(tag) == .orderedSame }
        }).first else { cancel(); return false }
        let item = AVSpeechUtterance(string: part.text)
        item.voice = selected
        item.rate = band.synthesisRate
        let ticket = requestID
        let player = SpokenAudio(history: history, speed: speakingExplanation ? .normal : playbackSpeed)
        playback = player
        phase = .speaking
        do {
            try player.start(item) { [weak self] success in
                guard let self, ticket == self.requestID else { return }
                self.playback = nil
                if success, self.playbackSpeed == .normal, let explanation {
                    self.speakingExplanation = true
                    if !self.play(explanation, band: band, onFailure: onFailure) { onFailure() }
                    return
                }
                self.speakingExplanation = false
                self.speakingPhraseID = nil
                self.phase = .ready
                if !success { onFailure() }
            }
            return true
        } catch {
            cancel()
            return false
        }
    }
}
