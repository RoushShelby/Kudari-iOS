import AVFoundation
import UIKit

/// The English voices on this iPhone. Picking one reads a sentence with it.
final class VoicePickerViewController: ListViewController {
    private var voices: [AVSpeechSynthesisVoice] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Voice"
        navigationItem.largeTitleDisplayMode = .never
        // A voice downloaded in the iPhone's settings shows up on the way back.
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: UIApplication.didBecomeActiveNotification, object: nil)
        reload()
    }

    @objc private func reload() {
        voices = VoicePickerViewController.available
        tableView.reloadData()
    }

    /// The best sounding first.
    private static var available: [AVSpeechSynthesisVoice] {
        // Newer versions of iOS add joke voices such as "Bubbles", and robot voices.
        let odd = ["com.apple.speech.synthesis.voice.", "com.apple.eloquence."]
        return AVSpeechSynthesisVoice.speechVoices().filter { voice in
            voice.language.hasPrefix("en") && !odd.contains { voice.identifier.hasPrefix($0) }
        }.sorted {
            ($0.quality.rawValue, $1.language == "en-US" ? 0 : 1, $1.name) > ($1.quality.rawValue, $0.language == "en-US" ? 0 : 1, $0.name)
        }
    }

    static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        let country = Locale(identifier: "en_US").localizedString(forRegionCode: String(voice.language.suffix(2)))
        // Apple puts "(Enhanced)" into some names by itself.
        let better = voice.quality == .enhanced && !voice.name.contains("(") ? ", enhanced" : ""
        return voice.name + (country.map { ", \($0)" } ?? "") + better
    }

    /// The picked voice for the row in Settings.
    static var picked: String { VoiceSpeaker.pickedVoice.map(label) ?? "Standard" }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { voices.count + 1 }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Better sounding voices are free to download in the iPhone's Settings, under Accessibility, Spoken Content, Voices, English."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let voice = indexPath.row == 0 ? nil : voices[indexPath.row - 1]
        let cell = RowCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = voice.map(VoicePickerViewController.label) ?? "Standard"
        cell.tintColor = Theme.accent
        cell.accessoryType = voice?.identifier == VoiceSpeaker.pickedVoice?.identifier ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        Preferences.voiceId = indexPath.row == 0 ? "" : voices[indexPath.row - 1].identifier
        tableView.reloadData()
        DriveSession.shared.testVoice()
    }
}
