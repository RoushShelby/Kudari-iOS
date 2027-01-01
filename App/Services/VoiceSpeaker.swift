import AVFoundation

/// Reads directions and pace notes out loud, turning music down while it talks.
final class VoiceSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, rally: Bool) {
        do {
            let audio = AVAudioSession.sharedInstance()
            // Plays with the ringer off too, as directions should.
            try audio.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try audio.setActive(true)
        } catch {
            NSLog("Kudari voice: %@", error.localizedDescription)
        }
        // A new call replaces one that is still being read: the older one is already late.
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let words = AVSpeechUtterance(string: text)
        words.voice = VoiceSpeaker.pickedVoice ?? AVSpeechSynthesisVoice(language: "en-US")
        words.rate = AVSpeechUtteranceDefaultSpeechRate * (rally ? 1.1 : 1)
        synthesizer.speak(words)
    }

    /// Nil for the standard voice, also when the picked one was deleted from the iPhone.
    static var pickedVoice: AVSpeechSynthesisVoice? {
        let id = Preferences.voiceId
        return id.isEmpty ? nil : AVSpeechSynthesisVoice(identifier: id)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { release() }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { release() }

    /// Brings the music back up.
    private func release() {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
