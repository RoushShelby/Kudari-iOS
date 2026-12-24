import KudariCore
import UIKit

/// Adds a ready-made car, or one shown with a photo of the real thing.
final class AddCarViewController: UIViewController, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private let scene = GarageSceneView()
    private let bodies = UISegmentedControl(items: GaragePreset.Body.allCases.map { $0.label })
    private let paints = UISegmentedControl(items: GaragePreset.Paint.allCases.map { $0.label })
    private let scenes = UISegmentedControl(items: GarageScene.allCases.map { $0.label })
    private let name = UITextField()

    private var preset: GaragePreset {
        GaragePreset(body: GaragePreset.Body.allCases[bodies.selectedSegmentIndex], paint: GaragePreset.Paint.allCases[paints.selectedSegmentIndex])
    }

    private var car: GarageCar {
        let typed = Trip.plainText(name.text ?? "", max: 40)
        return GarageCar(
            name: typed.isEmpty ? preset.name : typed, presetKey: preset.key,
            backgroundKey: GarageScene.allCases[scenes.selectedSegmentIndex].rawValue, createdAtMs: Clock.nowMs
        )
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Add a car"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .save, target: self, action: #selector(save))

        bodies.selectedSegmentIndex = 0
        paints.selectedSegmentIndex = 0
        scenes.selectedSegmentIndex = 1
        [bodies, paints, scenes].forEach { $0.addTarget(self, action: #selector(refresh), for: .valueChanged) }
        name.borderStyle = .roundedRect
        name.font = Theme.bodyFont(size: 17)
        name.returnKeyType = .done
        name.addTarget(name, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
        name.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let photo = ActionButton("Use a photo of my car", icon: "photo", color: .tertiarySystemFill, textColor: .label) { [weak self] in
            self?.pickPhoto()
        }
        let stack = UIStackView(.vertical, spacing: 14, [scene, name, bodies, paints, scenes, photo])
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
        name.placeholder = preset.name
        scene.show(car)
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func save() { add(car, photo: nil) }

    private func pickPhoto() {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = false
        picker.delegate = self
        present(picker, animated: true)
    }

    func imagePickerController(
        _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        guard let photo = info[.originalImage] as? UIImage else {
            picker.dismiss(animated: true)
            return
        }
        var own = car
        own.presetKey = ""
        if (name.text ?? "").isEmpty { own.name = "My car" }
        picker.dismiss(animated: true) { self.add(own, photo: photo.sceneSized()) }
    }

    private func add(_ car: GarageCar, photo: UIImage?) {
        let isFirst = GarageStore.shared.cars.isEmpty
        let earlier = TripStore.shared.summaries.filter { $0.vehicleId.isEmpty }.count
        GarageStore.shared.add(car, photo: photo)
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

private extension UIImage {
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
