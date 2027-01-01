import KudariCore
import UIKit

final class SettingsViewController: ListViewController {
    private enum Row {
        case choice(String, value: String, options: [String], pick: (Int) -> Void)
        case page(String, value: String, open: () -> UIViewController)
        case toggle(String, isOn: Bool, change: (Bool) -> Void)
        case action(String, () -> Void)
        case text(String, String)
    }

    private struct Section {
        let title: String
        var footer: String?
        let rows: [Row]
    }

    private var sections: [Section] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: Preferences.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: GlassStyle.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        sections = makeSections()
        tableView.reloadData()
    }

    private func choice<T: Equatable>(_ title: String, _ all: [T], _ current: T, _ label: (T) -> String, _ set: @escaping (T) -> Void) -> Row {
        .choice(title, value: label(current), options: all.map(label)) { set(all[$0]) }
    }

    private func makeSections() -> [Section] {
        [
            Section(title: "Map", footer: "Turn 3D off if the map stutters.", rows: [
                choice("Map look", MapLook.allCases, Preferences.mapLook, { $0.label }, { Preferences.mapLook = $0 }),
                .toggle("3D view while driving", isOn: Preferences.tiltedMap) { Preferences.tiltedMap = $0 },
                .page("Places on the map", value: places) { MapPlacesViewController() },
                .page("Offline maps", value: "") { OfflineMapsViewController() },
                choice("Speed", [SpeedUnit.mph, .kmh], Preferences.unit, { $0.label }, { Preferences.unit = $0 })
            ]),
            Section(title: "Look", rows: [
                .page("Glass", value: GlassStyle.look.preset?.rawValue.capitalized ?? "Your own") { GlassViewController() },
                .page("Color", value: Preferences.accent.label) { SettingsViewController.colorPicker() },
                choice("Light or dark", Appearance.allCases, Preferences.appearance, { $0.label }, { Preferences.appearance = $0 }),
                choice("Line behind the car", TrailStyle.allCases, Preferences.trailStyle, { $0.label }, { Preferences.trailStyle = $0 })
            ] + (Preferences.trailStyle == .speed ? [] : [
                choice("Line color", TrailColor.allCases, Preferences.trailColor, { $0.label }, { Preferences.trailColor = $0 })
            ])),
            Section(title: "Driving", footer: "A drive starts by itself while Kudari is open, and ends after five minutes parked.", rows: [
                .toggle("Start and stop by itself", isOn: Preferences.autoDrive) { Preferences.autoDrive = $0 },
                .toggle("Warn when over the limit", isOn: Preferences.speedAlert) { Preferences.speedAlert = $0 },
                .toggle("Avoid tolls", isOn: Preferences.avoidTolls) { Preferences.avoidTolls = $0 }
            ]),
            Section(title: "Voice", rows: [
                choice("Speaks", VoiceMode.allCases, Preferences.voiceMode, { $0.label }, { Preferences.voiceMode = $0 }),
                choice("Directions", VoiceStyle.allCases, Preferences.voiceStyle, { $0.label }, { Preferences.voiceStyle = $0 }),
                .page("Voice", value: VoicePickerViewController.picked) { VoicePickerViewController() },
                choice("Timing", CalloutTiming.allCases, Preferences.calloutTiming, { $0.label }, { Preferences.calloutTiming = $0 }),
                .action("Try the voice") { DriveSession.shared.testVoice() }
            ]),
            Section(title: "Stages", footer: "When off, a run that spends 10 seconds over the posted limit finishes without a time.", rows: [
                .toggle("Time runs over the limit", isOn: Preferences.timeStagesOverLimit) { Preferences.timeStagesOverLimit = $0 }
            ]),
            Section(title: "Backup", footer: "Drives, cars, friends' cards, stages, places and settings in one file. The Android app reads the drives in it.", rows: [
                .action("Back up everything") { [weak self] in self?.exportBackup() },
                .action("Import a backup") { [weak self] in self?.pickBackup() }
            ]),
            Section(title: "About", footer: "Obey posted signs and real road conditions. Limits, routes and maps can be wrong.", rows: [
                .page("How Kudari works", value: "") { GuideViewController() },
                .toggle("Show GPS and frame rate", isOn: Preferences.showTestInfo) { Preferences.showTestInfo = $0 },
                .action("Licenses and credits") { [weak self] in
                    self?.navigationController?.pushViewController(CreditsViewController(), animated: true)
                },
                .text("Version", version)
            ])
        ]
    }

    private var places: String {
        let count = PlaceKind.allCases.count - Preferences.hiddenPlaces.count
        return count == 0 ? "None" : count == PlaceKind.allCases.count ? "All" : "\(count)"
    }

    static func colorPicker() -> UIViewController {
        let all = AccentColor.allCases
        let icons = all.map { color in
            UIGraphicsImageRenderer(size: CGSize(width: 28, height: 28)).image { _ in
                color.color.setFill()
                UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 28, height: 28)).fill()
            }.withRenderingMode(.alwaysOriginal)
        }
        return ChoiceViewController("Color", all.map { $0.label }, icons: icons, picked: all.firstIndex(of: Preferences.accent)) {
            guard all[$0] != Preferences.accent, !DriveSession.shared.isDriving else { return }
            Preferences.accent = all[$0]
            (UIApplication.shared.delegate as? AppDelegate)?.recolor()
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].rows.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].title }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { sections[section].footer }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = RowCell(style: .value1, reuseIdentifier: nil)
        switch sections[indexPath.section].rows[indexPath.row] {
        case .choice(let title, let value, _, _):
            cell.textLabel?.text = title
            cell.detailTextLabel?.text = value
            cell.accessoryType = .disclosureIndicator
        case .page(let title, let value, _):
            cell.textLabel?.text = title
            cell.detailTextLabel?.text = value
            cell.accessoryType = .disclosureIndicator
        case .toggle(let title, let isOn, let change):
            cell.textLabel?.text = title
            cell.selectionStyle = .none
            cell.accessoryView = Switch(isOn, change)
        case .action(let title, _):
            cell.textLabel?.text = title
            cell.textLabel?.textColor = Theme.accent
        case .text(let title, let value):
            cell.textLabel?.text = title
            cell.detailTextLabel?.text = value
            cell.selectionStyle = .none
        }
        if let title = cell.textLabel?.text, let icon = icons[title] {
            cell.imageView?.image = UIImage.tile(icon.0, icon.1)
        }
        return cell
    }

    private let icons: [String: (String, UIColor)] = [
        "Map look": ("map.fill", .systemGreen), "3D view while driving": ("cube.fill", .systemBlue), "Places on the map": ("mappin.and.ellipse", .systemRed), "Offline maps": ("arrow.down.circle.fill", .systemTeal),
        "Speed": ("speedometer", Theme.accent), "Glass": ("circle.lefthalf.fill", .systemIndigo), "Light or dark": ("moon.fill", .systemPurple),
        "Color": ("paintbrush.fill", Theme.accent), "Line behind the car": ("scribble", .systemPink), "Line color": ("pencil.tip", .systemOrange),
        "Start and stop by itself": ("play.fill", .systemGreen), "Warn when over the limit": ("exclamationmark.triangle.fill", .systemRed),
        "Avoid tolls": ("dollarsign.circle.fill", .systemGray), "Speaks": ("speaker.2.fill", .systemPink),
        "Voice": ("waveform", .systemPurple), "How Kudari works": ("questionmark.circle.fill", .systemBlue),
        "Directions": ("arrow.turn.up.right", .systemBlue), "Timing": ("timer", .systemOrange), "Try the voice": ("play.circle.fill", .systemGray),
        "Time runs over the limit": ("flag.fill", Theme.accent), "Back up everything": ("square.and.arrow.up.fill", .systemBlue),
        "Import a backup": ("square.and.arrow.down.fill", .systemGreen), "Show GPS and frame rate": ("waveform.path.ecg", .systemGray),
        "Licenses and credits": ("doc.text.fill", .systemGray), "Version": ("info.circle.fill", .systemGray)
    ]

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch sections[indexPath.section].rows[indexPath.row] {
        case .choice(let title, let value, let options, let pick):
            let list = ChoiceViewController(title, options, picked: options.firstIndex(of: value), pick: pick)
            navigationController?.pushViewController(list, animated: true)
        case .page("Color", _, _) where DriveSession.shared.isDriving:
            showAlert("A drive is running", "End it before changing the color.")
        case .page(_, _, let open):
            navigationController?.pushViewController(open(), animated: true)
        case .action(_, let run):
            run()
        case .toggle, .text:
            break
        }
    }

    private final class Switch: UISwitch {
        private let change: (Bool) -> Void

        init(_ isOn: Bool, _ change: @escaping (Bool) -> Void) {
            self.change = change
            super.init(frame: .zero)
            self.isOn = isOn
            onTintColor = Theme.accent
            addTarget(self, action: #selector(flipped), for: .valueChanged)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        @objc private func flipped() {
            // Lets the switch finish sliding before the table is rebuilt.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [change, isOn] in change(isOn) }
        }
    }
}

/// The license texts of what the app is built on, which have to come with it.
final class CreditsViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Licenses and credits"
        let text = UITextView()
        text.isEditable = false
        text.font = Theme.bodyFont(size: 13)
        text.dataDetectorTypes = .link
        text.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
        let files = [("LICENSE", nil), ("MapLibre-BSD", "txt"), ("libwebp-BSD", "txt"), ("MagicTouch-Apache", "txt"), ("Geist-OFL", "txt"), ("SairaCondensed-OFL", "txt")]
        let licenses = files.compactMap { name, type in
            Bundle.main.url(forResource: name, withExtension: type).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
        text.text = ([Self.data] + licenses).joined(separator: "\n\n———\n\n")
        view.addSubview(text)
        text.pin(to: view)
    }

    private static let data = """
    Map data © OpenStreetMap contributors, https://www.openstreetmap.org/copyright
    Map tiles by OpenFreeMap © OpenMapTiles, drawn with MapLibre
    Satellite pictures: Esri, Maxar, Earthstar Geographics, and the GIS User Community
    Routes by OSRM and by Valhalla (FOSSGIS)
    Place search by Apple and Photon (Komoot)
    Speed limits from the Overpass API
    """
}
