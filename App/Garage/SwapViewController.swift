import AVFoundation
import KudariCore
import UIKit

/// Swapping car cards face to face: one phone shows its codes and the other scans them, without
/// internet. Works with the Android app too.
final class SwapViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let ways = UISegmentedControl(items: ["Show my card", "Scan a friend"])
    private let note = UILabel.make(Theme.bodyFont(size: 15), .secondaryLabel, lines: 0)
    private let code = UIImageView()
    private let camera = CameraView()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let settings = ActionButton("Allow the camera in Settings", icon: "camera.fill") {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private var codes: [UIImage] = []
    private var order: [Int] = []
    private var timer: Timer?
    private var brightness: CGFloat?
    private var receiver = FriendCardReceiver()
    private var cardCode = ""
    private var lastText = ""

    private var isScanning: Bool { ways.selectedSegmentIndex == 1 }

    init(scanning: Bool = false) {
        super.init(nibName: nil, bundle: nil)
        ways.selectedSegmentIndex = scanning ? 1 : 0
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Swap cards"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground
        ways.addTarget(self, action: #selector(changedWay), for: .valueChanged)

        // Black on white with a clear edge in every look: cameras need that.
        let paper = UIView()
        paper.backgroundColor = .white
        paper.layer.cornerRadius = 18
        paper.clipsToBounds = true
        code.contentMode = .scaleAspectFit
        code.layer.magnificationFilter = .nearest
        code.isAccessibilityElement = true
        code.accessibilityLabel = "QR code of your card"
        paper.addSubview(code)
        code.pin(to: paper, insets: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20))
        paper.addSubview(camera)
        camera.pin(to: paper)
        paper.heightAnchor.constraint(equalTo: paper.widthAnchor).isActive = true

        note.textAlignment = .center
        progress.progressTintColor = Theme.accent
        let stack = UIStackView(.vertical, spacing: 16, [ways, paper, progress, note, settings])
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.pin(to: scroll, insets: UIEdgeInsets(top: 16, left: 20, bottom: 24, right: 20))
        stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -40).isActive = true

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(pause), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stop()
    }

    @objc private func pause() { stop() }
    @objc private func resume() { if view.window != nil, presentedViewController == nil { start() } }

    @objc private func changedWay() {
        stop()
        start()
    }

    private func start() {
        stop()
        progress.isHidden = true
        settings.isHidden = true
        camera.isHidden = !isScanning
        if isScanning { startScanning() } else { startShowing() }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        camera.stop()
        if let before = brightness { UIScreen.main.brightness = before }
        brightness = nil
        if !DriveSession.shared.isDriving { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: Showing

    private func startShowing() {
        guard let car = GarageStore.shared.activeCar else {
            note.text = "Add a car to your Garage first, so there is a card to share."
            return
        }
        let (card, photo) = GarageStore.shared.friendCard(for: car)
        let texts = [FriendCardCode.encode(card)] + (photo.map(FriendCardCode.encode(picture:)) ?? [])
        codes = texts.compactMap(SwapViewController.qrCode)
        code.image = codes.first
        note.text = "On your friend's phone: Garage, Swap cards, Scan a friend. This sends your \(car.name). Then scan their code to get theirs."
            + (codes.count > 1 ? " The code keeps changing because your photo comes with it, so hold still for a moment." : "")
        brightness = UIScreen.main.brightness
        UIScreen.main.brightness = 1
        UIApplication.shared.isIdleTimerDisabled = true
        guard codes.count > 1 else { return }
        order = []
        timer = Timer.scheduledTimer(withTimeInterval: 0.13, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.order.isEmpty { self.order = FriendCardCode.playOrder(pieces: self.codes.count - 1) }
            self.code.image = self.codes[self.order.removeFirst()]
        }
    }

    private static let context = CIContext()

    /// One pixel a square; the view makes it bigger with sharp edges.
    private static func qrCode(_ text: String) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        return filter.outputImage.flatMap { context.createCGImage($0, from: $0.extent) }.map { UIImage(cgImage: $0) }
    }

    // MARK: Scanning

    private func startScanning() {
        receiver = FriendCardReceiver()
        cardCode = ""
        lastText = ""
        note.text = "Point the camera at the code on your friend's phone."
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            if !camera.start(self) { note.text = "The camera could not start." }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { _ in
                DispatchQueue.main.async { if self.view.window != nil, self.isScanning { self.start() } }
            }
        default:
            note.text = "Kudari needs the camera to scan a card."
            settings.isHidden = false
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        for case let object as AVMetadataMachineReadableCodeObject in objects {
            if let text = object.stringValue { read(text) }
        }
    }

    private func read(_ text: String) {
        guard isScanning, camera.isRunning, text != lastText else { return }
        lastText = text
        let scan = FriendCardCode.decode(text)
        switch scan {
        case .card: cardCode = text
        case .piece: break
        case .link:
            note.text = "That code links two Android phones. On the Android phone, tap \"Phones won't link? Only send my card\", then scan again."
            return
        case .needsUpdate:
            note.text = "That card comes from a newer Kudari. Update this one to read it."
            return
        case .notACard:
            note.text = "That isn't a Kudari card."
            return
        }
        guard let state = receiver.accept(scan) else { return }
        if GarageStore.shared.cars.contains(where: { $0.id == state.card.id }) {
            note.text = "That is one of your own cards."
            return
        }
        note.text = "Getting \(state.card.carName). Keep the camera on the code."
        progress.isHidden = state.total == 0
        progress.progress = state.total == 0 ? 0 : Float(state.have) / Float(state.total)
        guard state.isDone else { return }
        stop()
        FriendBinder.shared.add(cardCode, pictures: state.pictures)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard let navigation = navigationController, let new = FriendBinder.shared.cards.first, let card = new.card else { return }
        // Back from the new card goes to the Garage, not to the camera.
        navigation.setViewControllers(navigation.viewControllers.dropLast() + [CardViewController(new, card)], animated: true)
    }
}

/// The back camera, looking for QR codes. Nothing it sees is saved.
private final class CameraView: UIView {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.kudari.camera")
    private(set) var isRunning = false

    override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    /// False when there is no camera to use.
    func start(_ delegate: AVCaptureMetadataOutputObjectsDelegate) -> Bool {
        backgroundColor = .black
        if session.inputs.isEmpty {
            let output = AVCaptureMetadataOutput()
            guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input), session.canAddOutput(output)
            else { return false }
            session.sessionPreset = .hd1280x720
            session.addInput(input)
            session.addOutput(output)
            guard output.availableMetadataObjectTypes.contains(.qr) else { return false }
            output.metadataObjectTypes = [.qr]
            output.setMetadataObjectsDelegate(delegate, queue: .main)
            let preview = layer as? AVCaptureVideoPreviewLayer
            preview?.videoGravity = .resizeAspectFill
            preview?.session = session
        }
        isRunning = true
        queue.async { [session] in session.startRunning() }
        return true
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        queue.async { [session] in session.stopRunning() }
    }
}
