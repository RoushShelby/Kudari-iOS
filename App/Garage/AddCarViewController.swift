import KudariCore
import MobileCoreServices
import UIKit

/// Adds a car: a ready-made one, a chibi one made from the driver's own photo, or the photo itself.
/// With `car` it only gives that car another chibi picture.
final class AddCarViewController: UIViewController {
    private let changing: GarageCar?
    private let scene = GarageSceneView()
    private let bodies = UISegmentedControl(items: GaragePreset.Body.allCases.map { $0.label })
    private let paints = UISegmentedControl(items: GaragePreset.Paint.allCases.map { $0.label })
    private let scenes = UISegmentedControl(items: GarageScene.allCases.map { $0.label })
    private let name = UITextField()
    private lazy var readyMade = ActionButton("Use a ready-made car", icon: "arrow.uturn.left", color: .tertiarySystemFill, textColor: .label) { [weak self] in
        self?.use(art: nil, facesRight: false)
    }
    private let photos = PhotoPicker()

    /// The driver's own chibi picture, or the photo of the real car.
    private var art: UIImage?
    private var artFacesRight = false
    private var realPhoto: UIImage?

    private var preset: GaragePreset {
        GaragePreset(body: GaragePreset.Body.allCases[bodies.selectedSegmentIndex], paint: GaragePreset.Paint.allCases[paints.selectedSegmentIndex])
    }
    private var isOwn: Bool { art != nil || realPhoto != nil }

    private var car: GarageCar {
        var car = changing ?? GarageCar(name: "", presetKey: "", createdAtMs: Clock.nowMs)
        car.presetKey = isOwn ? "" : preset.key
        car.photoFirst = realPhoto != nil
        car.artFacesRight = artFacesRight
        guard changing == nil else { return car }
        let typed = Trip.plainText(name.text ?? "", max: 40)
        car.name = typed.isEmpty ? defaultName : typed
        car.backgroundKey = GarageScene.allCases[scenes.selectedSegmentIndex].rawValue
        return car
    }
    private var defaultName: String { isOwn ? "My car" : preset.name }

    init(changing car: GarageCar? = nil) {
        changing = car
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = changing == nil ? "Add a car" : "Chibi car"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .save, target: self, action: #selector(save))

        bodies.selectedSegmentIndex = changing?.preset.flatMap { GaragePreset.Body.allCases.firstIndex(of: $0.body) } ?? 0
        paints.selectedSegmentIndex = changing?.preset.flatMap { GaragePreset.Paint.allCases.firstIndex(of: $0.paint) } ?? 0
        scenes.selectedSegmentIndex = 1
        [bodies, paints, scenes].forEach { $0.addTarget(self, action: #selector(refresh), for: .valueChanged) }
        name.borderStyle = .roundedRect
        name.font = Theme.bodyFont(size: 17)
        name.returnKeyType = .done
        name.addTarget(name, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
        name.heightAnchor.constraint(equalToConstant: 44).isActive = true
        [name, scenes].forEach { $0.isHidden = changing != nil }

        let heading = UILabel.make(Theme.bodyFont(size: 20, .bold))
        heading.text = "Your own car"
        var choices: [UIView] = [
            ChoiceCard("wand.and.stars", "Chibi my car", "Turns a photo from the side into a chibi car, right on this phone.") { [weak self] in
                self?.squish()
            },
            ChoiceCard("paintbrush.fill", "Draw it with Gemini", "Your own Gemini app draws it, as in Kudari for Android.") { [weak self] in
                self?.openGemini()
            }
        ]
        if changing == nil {
            choices.append(ChoiceCard("photo.fill", "Use the photo as it is", "Shows your real car. Friends don't get the photo unless you turn that on.") { [weak self] in
                guard let self = self else { return }
                self.photos.pick(from: self) { self.use(photo: $0.sceneSized()) }
            })
        }
        let stack = UIStackView(.vertical, spacing: 14, [scene, readyMade, bodies, paints, name, scenes, heading] + choices)
        stack.setCustomSpacing(26, after: scenes)
        choices.dropLast().forEach { stack.setCustomSpacing(10, after: $0) }
        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .onDrag
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.pin(to: scroll, insets: UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16))
        stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -32).isActive = true
        refresh()
    }

    @objc private func refresh() {
        name.placeholder = defaultName
        [bodies, paints].forEach { $0.isHidden = isOwn }
        readyMade.isHidden = !isOwn
        scenes.isHidden = changing != nil || realPhoto != nil
        scene.show(car, picture: realPhoto ?? art ?? UIImage(named: "\(preset.key).png"))
    }

    @objc private func close() { dismiss(animated: true) }

    // MARK: Own pictures

    private func use(art new: UIImage?, facesRight: Bool) {
        art = new
        artFacesRight = facesRight
        realPhoto = nil
        refresh()
        navigationController?.popToViewController(self, animated: true)
    }

    private func use(photo: UIImage) {
        art = nil
        realPhoto = photo
        refresh()
    }

    private func squish() {
        photos.pick(from: self) { [weak self] in self?.squish($0) }
    }

    func squish(_ photo: UIImage) {
        let scene = changing?.backgroundKey ?? GarageScene.allCases[scenes.selectedSegmentIndex].rawValue
        let page = SquishViewController(photo: photo, scene: scene) { [weak self] in self?.use(art: $0, facesRight: $1) }
        navigationController?.pushViewController(page, animated: true)
    }

    private func openGemini() {
        navigationController?.pushViewController(GeminiViewController { [weak self] in self?.use(art: $0, facesRight: false) }, animated: true)
    }

    // MARK: Saving

    @objc func save() {
        let car = self.car
        guard changing == nil else {
            GarageStore.shared.update(car, art: art)
            close()
            return
        }
        let isFirst = GarageStore.shared.cars.isEmpty
        let earlier = TripStore.shared.summaries.filter { $0.vehicleId.isEmpty }.count
        GarageStore.shared.add(car, photo: realPhoto, art: art)
        guard isFirst, earlier > 0 else {
            close()
            return
        }
        let ask = UIAlertController(
            title: "Count your earlier drives?",
            message: "\(earlier) saved \(earlier == 1 ? "drive has" : "drives have") no car yet. \(car.name) can get the XP for them.",
            preferredStyle: .alert
        )
        ask.addAction(UIAlertAction(title: "Not now", style: .cancel) { _ in self.close() })
        ask.addAction(UIAlertAction(title: "Count them", style: .default) { _ in
            TripStore.shared.adopt(car.id)
            self.close()
        })
        present(ask, animated: true)
    }
}

/// A big row with an icon, what it does and why.
final class ChoiceCard: UIControl {
    private let onTap: () -> Void

    init(_ icon: String, _ title: String, _ text: String, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        backgroundColor = Theme.card
        layer.cornerRadius = Theme.corner
        layer.cornerCurve = .continuous
        let picture = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)))
        picture.tintColor = .white
        picture.contentMode = .center
        picture.backgroundColor = Theme.accent
        picture.layer.cornerRadius = 12
        picture.layer.cornerCurve = .continuous
        picture.size(46, 46)
        let heading = UILabel.make(Theme.bodyFont(size: 17, .semibold), lines: 0)
        heading.text = title
        let note = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
        note.text = text
        let arrow = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
        arrow.tintColor = .tertiaryLabel
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        arrow.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = UIStackView(.vertical, spacing: 2, [heading, note])
        let row = UIStackView(.horizontal, spacing: 14, alignment: .center, [picture, words, arrow])
        row.isUserInteractionEnabled = false
        addSubview(row)
        row.pin(to: self, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 16))
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityHint = text
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { Motion.press(self, isHighlighted) } } }

    @objc private func tapped() { onTap() }
}

/// Asks for a photo from the camera or the photo library.
final class PhotoPicker: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private var onPick: ((UIImage) -> Void)?

    func pick(from page: UIViewController, then done: @escaping (UIImage) -> Void) {
        onPick = done
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            open(.photoLibrary, page)
            return
        }
        let ask = UIAlertController(title: nil, message: "The whole car from the side, with a little room around it, works best.", preferredStyle: .actionSheet)
        ask.addAction(UIAlertAction(title: "Take Photo", style: .default) { _ in self.open(.camera, page) })
        ask.addAction(UIAlertAction(title: "Choose from Library", style: .default) { _ in self.open(.photoLibrary, page) })
        ask.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ask.popoverPresentationController?.sourceView = page.view
        ask.popoverPresentationController?.sourceRect = CGRect(x: page.view.bounds.midX, y: page.view.bounds.maxY, width: 0, height: 0)
        page.present(ask, animated: true)
    }

    private func open(_ source: UIImagePickerController.SourceType, _ page: UIViewController) {
        let picker = UIImagePickerController()
        picker.sourceType = source
        picker.mediaTypes = [kUTTypeImage as String]
        picker.delegate = self
        page.present(picker, animated: true)
    }

    func imagePickerController(
        _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        let photo = info[.originalImage] as? UIImage, done = onPick
        onPick = nil
        picker.dismiss(animated: true) { if let photo = photo { done?(photo) } }
    }
}

/// How a photo becomes a chibi car with the driver's own Gemini app. Kudari itself sends nothing.
final class GeminiViewController: UIViewController {
    private let onDone: (UIImage) -> Void
    private let photos = PhotoPicker()
    private let details = UITextField()
    private let status = UILabel.make(Theme.bodyFont(size: 16), Theme.danger, lines: 0)

    init(onDone: @escaping (UIImage) -> Void) {
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Draw it with Gemini"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground
        details.borderStyle = .roundedRect
        details.placeholder = "Year, make, model and color"
        details.font = Theme.bodyFont(size: 17)
        details.returnKeyType = .done
        details.addTarget(details, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
        details.heightAnchor.constraint(equalToConstant: 44).isActive = true
        func gray(_ title: String, _ icon: String, _ work: @escaping () -> Void) -> UIView {
            ActionButton(title, icon: icon, color: .tertiarySystemFill, textColor: .label, onTap: work)
        }
        let steps = [
            step(1, "Only the first time: open the Kudari car style and tap Add to Library, so your car matches the others.", [
                gray("Get the style", "paintpalette.fill") { UIApplication.shared.open(URL(string: ChibiPrompt.styleLink)!) }
            ]),
            step(2, "Say what car it is and pick a photo. Kudari copies the instructions. Then choose Gemini, or save the photo and add it there yourself.", [
                details, ActionButton("Pick a photo and share it", icon: "square.and.arrow.up") { [weak self] in self?.sharePhoto() }
            ]),
            step(3, "In Gemini, paste the instructions, pick the style and send. Save the finished picture to your photos.", []),
            step(4, "Come back here. Kudari cuts the car out of the plain background.", [
                gray("Pick the finished picture", "photo.fill") { [weak self] in self?.pickFinished() }, status
            ])
        ]
        status.isHidden = true
        let stack = UIStackView(.vertical, spacing: 12, steps)
        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .onDrag
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.pin(to: scroll, insets: UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16))
        stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -32).isActive = true
    }

    private func step(_ number: Int, _ text: String, _ controls: [UIView]) -> UIView {
        let badge = UILabel.make(.systemFont(ofSize: 16, weight: .bold), .white)
        badge.text = "\(number)"
        badge.textAlignment = .center
        badge.backgroundColor = Theme.accent
        badge.layer.cornerRadius = 15
        badge.clipsToBounds = true
        badge.size(30, 30)
        let words = UILabel.make(Theme.bodyFont(size: 16), lines: 0)
        words.text = text
        let row = UIStackView(.horizontal, spacing: 12, alignment: .top, [badge, words])
        let content = UIStackView(.vertical, spacing: 12, [row] + controls)
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = Theme.corner
        card.layer.cornerCurve = .continuous
        card.addSubview(content)
        content.pin(to: card, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
        return card
    }

    private func sharePhoto() {
        photos.pick(from: self) { [weak self] photo in
            guard let self = self else { return }
            UIPasteboard.general.string = ChibiPrompt.text(car: self.details.text ?? "")
            // A copy, without the place the photo was taken.
            self.share([photo.scaled(toFit: 2048)])
        }
    }

    private func pickFinished() {
        photos.pick(from: self) { [weak self] in self?.cut($0) }
    }

    private func cut(_ picture: UIImage) {
        status.isHidden = false
        status.textColor = .secondaryLabel
        status.text = "Cutting it out\u{2026}"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = picture.scaled(toFit: 1024).pixels().map(ChibiCutout.cut)
            let art = result.flatMap { try? $0.get() }.flatMap { UIImage(CarSquish.picture(ofFinished: $0)) }
            DispatchQueue.main.async {
                if let art = art {
                    self.onDone(art)
                    return
                }
                self.status.textColor = Theme.danger
                switch result {
                case .failure(.noFlatBackdrop): self.status.text = "That picture doesn't have a plain, one-color background. For a photo of your real car, use Chibi my car instead."
                case .failure(.darkBackdrop): self.status.text = "That background is too dark to tell from the tires. Ask Gemini to make it bright yellow or blue."
                case .failure(.noCar): self.status.text = "Kudari couldn't find a car on that background."
                default: self.status.text = "Kudari couldn't open that picture."
                }
            }
        }
    }
}

extension UIImage {
    /// The middle of the photo at the size of a scene. Only its pixels are kept, so the place it was
    /// taken is not.
    func sceneSized() -> UIImage {
        let box = CGSize(width: 1280, height: 720)
        let scale = max(box.width / size.width, box.height / size.height)
        let filled = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: box, format: format).image { _ in
            draw(in: CGRect(x: (box.width - filled.width) / 2, y: (box.height - filled.height) / 2, width: filled.width, height: filled.height))
        }
    }
}
