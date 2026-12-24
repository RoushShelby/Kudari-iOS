import KudariCore
import UIKit

/// The first start: how the map looks, how turns are read out, and what happens with the location,
/// before iOS asks for it.
final class SetupViewController: UIViewController {
    private struct Option {
        let title: String
        let detail: String
        let isPicked: () -> Bool
        let pick: () -> Void
    }

    private let onDone: () -> Void
    private var step = 0
    private let heading = UILabel.make(Theme.speedFont(size: 38), .label, lines: 0)
    private let intro = UILabel.make(Theme.bodyFont(size: 17), .secondaryLabel, lines: 0)
    private let content = UIStackView(.vertical, spacing: 12, [])
    private let scroll = UIScrollView()
    private let progress = UIPageControl()
    private lazy var nextButton = ActionButton("Next") { [weak self] in self?.goOn() }
    private lazy var backButton = ActionButton("Back", color: .clear, textColor: Theme.accent) { [weak self] in
        self?.step -= 1
        self?.show()
    }

    init(onDone: @escaping () -> Void) {
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        progress.numberOfPages = 3
        progress.isUserInteractionEnabled = false
        progress.currentPageIndicatorTintColor = Theme.accent
        progress.pageIndicatorTintColor = .tertiaryLabel
        let page = UIStackView(.vertical, spacing: 10, [heading, intro, content])
        page.setCustomSpacing(20, after: intro)
        page.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(page)
        let bottom = UIStackView(.vertical, spacing: 4, [progress, nextButton, backButton])
        for part in [scroll, bottom] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -8),
            page.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 28),
            page.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12),
            page.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
            page.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
            page.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
            bottom.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20),
            bottom.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -20),
            bottom.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8)
        ])
        show()
    }

    private func goOn() {
        guard step == 2 else {
            step += 1
            show()
            return
        }
        Preferences.isSetUp = true
        dismiss(animated: true, completion: onDone)
    }

    private func show() {
        progress.currentPage = step
        backButton.isHidden = step == 0
        nextButton.set(title: step == 2 ? "Got it, continue" : "Next", icon: nil)
        scroll.setContentOffset(.zero, animated: false)
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch step {
        case 0:
            heading.text = "Pick your look"
            intro.text = "You can change it later in Settings."
            let details: [MapLook: String] = [
                .minimal: "Clean and quiet, with a neutral gray map.",
                .modern: "A themed map with 3D buildings.",
                .rally: "A dirt-road map, and turns read out as pace notes.",
                .satellite: "Pictures from above. Needs internet."
            ]
            list([.modern, .rally, .minimal, .satellite].map { look in
                Option(title: look.label, detail: details[look] ?? "", isPicked: { Preferences.mapLook == look }, pick: {
                    Preferences.mapLook = look
                    Preferences.voiceStyle = look == .rally ? .paceNotes : .standard
                })
            })
        case 1:
            heading.text = "Pick your voice"
            intro.text = "How much Kudari says while you drive."
            let details: [VoiceMode: String] = [
                .directions: "Turns, and alerts you have on.",
                .alertsOnly: "Only alerts, such as going over the limit. Those start off, and you turn them on in Settings.",
                .off: "Nothing at all."
            ]
            list(VoiceMode.allCases.map { mode in
                Option(title: mode.label, detail: details[mode] ?? "", isPicked: { Preferences.voiceMode == mode }, pick: { Preferences.voiceMode = mode })
            })
        default:
            heading.text = "Your location and data"
            intro.text = "Read this before your iPhone asks for your location."
            for text in [
                "Kudari uses your precise location for the map, your speed and speed limits, and to record drives. A drive keeps recording with the screen off, until you end it.",
                "Your drives, stages and cars stay on this iPhone. There is no account, and Kudari has no server of its own.",
                "To draw the map, search, find speed limits and plan routes, the places you look at or drive through and your search words go to free map services: OpenFreeMap, OSRM, Photon, public Overpass and Valhalla servers with OpenStreetMap data, and Esri for satellite pictures.",
                "There are no ads and no tracking."
            ] {
                let label = UILabel.make(Theme.bodyFont(size: 17), .label, lines: 0)
                label.text = text
                content.addArrangedSubview(boxed(label))
            }
        }
    }

    private func boxed(_ inside: UIView) -> UIView {
        let box = UIView()
        box.backgroundColor = Theme.card
        box.layer.cornerRadius = Theme.corner
        box.addSubview(inside)
        inside.pin(to: box, insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))
        return box
    }

    private func list(_ options: [Option]) {
        for option in options {
            content.addArrangedSubview(OptionButton(option.title, option.detail, isPicked: option.isPicked()) { [weak self] in
                option.pick()
                self?.show()
            })
        }
    }

    private final class OptionButton: UIControl {
        private let onTap: () -> Void

        init(_ title: String, _ detail: String, isPicked: Bool, onTap: @escaping () -> Void) {
            self.onTap = onTap
            super.init(frame: .zero)
            backgroundColor = Theme.card
            layer.cornerRadius = Theme.corner
            layer.borderWidth = isPicked ? 2 : 0
            layer.borderColor = Theme.accent.cgColor
            let name = UILabel.make(Theme.bodyFont(size: 18))
            name.text = title
            let about = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
            about.text = detail
            let check = UIImageView(image: UIImage(systemName: isPicked ? "checkmark.circle.fill" : "circle"))
            check.tintColor = isPicked ? Theme.accent : .tertiaryLabel
            check.setContentHuggingPriority(.required, for: .horizontal)
            check.setContentCompressionResistancePriority(.required, for: .horizontal)
            let row = UIStackView(.horizontal, spacing: 12, alignment: .center, [UIStackView(.vertical, spacing: 3, [name, about]), check])
            row.isUserInteractionEnabled = false
            addSubview(row)
            row.pin(to: self, insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))
            isAccessibilityElement = true
            accessibilityLabel = "\(title). \(detail)"
            accessibilityTraits = isPicked ? [.button, .selected] : .button
            addTarget(self, action: #selector(tapped), for: .touchUpInside)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        @objc private func tapped() { onTap() }
    }
}
