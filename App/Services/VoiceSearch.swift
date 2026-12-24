import AVFoundation
import Speech

/// Turns a spoken place into text, with the speech recognition that is part of iOS.
final class VoiceSearch {
    enum Failure { case notAllowed, notWorking }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Timer?
    private var heard = ""
    private var onWords: ((String) -> Void)?
    private var onEnd: ((Failure?) -> Void)?

    private(set) var isListening = false

    /// `words` is called again and again with everything heard so far, `end` once.
    func start(words: @escaping (String) -> Void, end: @escaping (Failure?) -> Void) {
        guard !isListening else { return }
        isListening = true
        heard = ""
        onWords = words
        onEnd = end
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioSession.sharedInstance().requestRecordPermission { mayRecord in
                DispatchQueue.main.async {
                    guard self.isListening else { return }
                    guard status == .authorized, mayRecord else { return self.finish(.notAllowed) }
                    self.listen()
                }
            }
        }
    }

    func stop() { finish(nil) }

    private func listen() {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else { return finish(.notWorking) }
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { return finish(.notWorking) }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // Without a working microphone, listening to it would crash.
        guard format.sampleRate > 0, format.channelCount > 0 else { return finish(.notWorking) }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .search
        self.request = request
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, self.request === request else { return }
                if let text = result?.bestTranscription.formattedString, !text.isEmpty {
                    self.heard = text
                    self.onWords?(text)
                    // A pause means that the name is complete.
                    self.wait(1.5)
                }
                if error != nil || result?.isFinal == true { self.finish(self.heard.isEmpty && error != nil ? .notWorking : nil) }
            }
        }
        engine.prepare()
        do { try engine.start() } catch { return finish(.notWorking) }
        wait(7)
    }

    private func wait(_ seconds: Double) {
        silence?.invalidate()
        silence = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.finish(nil) }
    }

    private func finish(_ failure: Failure?) {
        guard isListening else { return }
        isListening = false
        silence?.invalidate()
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let end = onEnd
        onWords = nil
        onEnd = nil
        end?(failure)
    }
}
