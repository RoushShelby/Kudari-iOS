import KudariCore
import UIKit

/// The cars, their levels and what they have earned.
final class GarageViewController: ListViewController {
    private var sections: [GaragePart] = []
    private let store = GarageStore.shared
    private let header = UIView()
    private let scene = GarageSceneView()
    private let name = UILabel.make(Theme.speedFont(size: 34))
    private let rank = UILabel.make(Theme.bodyFont(size: 17, .semibold), Theme.accent)

    private var car: GarageCar? { store.activeCar }
    private var progress: GarageProgress { car.map(store.progress) ?? GarageProgress() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Garage"
        navigationItem.rightBarButtonItem = .round("plus", "Add a car", self, #selector(addCar))
        navigationItem.leftBarButtonItem = .round("slider.horizontal.3", "Choose what the Garage shows", self, #selector(customize))
        scene.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tappedScene)))
        let stack = UIStackView(.vertical, spacing: 4, [scene, name, rank])
        stack.setCustomSpacing(10, after: scene)
        header.addSubview(stack)
        stack.pin(to: header, insets: UIEdgeInsets(top: 4, left: 16, bottom: 8, right: 16))
        tableView.tableHeaderView = header

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(reload), name: GarageStore.changed, object: nil)
        center.addObserver(self, selector: #selector(reload), name: RoadBookStore.changed, object: nil)
        center.addObserver(self, selector: #selector(reload), name: FriendBinder.changed, object: nil)
        center.addObserver(self, selector: #selector(reload), name: Preferences.changed, object: nil)
        reload()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // A table doesn't size its header by itself.
        let size = header.systemLayoutSizeFitting(
            CGSize(width: tableView.bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
        if header.frame.height != size.height || header.frame.width != tableView.bounds.width {
            header.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: size.height)
            tableView.tableHeaderView = header
        }
    }

    @objc private func reload() {
        sections = car == nil ? [] : Preferences.garageOrder.filter { !$0.canHide || !Preferences.hiddenGarageParts.contains($0) }
        scene.show(car)
        name.text = car?.name ?? "Your garage is empty"
        rank.text = car == nil ? "Add a car to earn XP with every drive." : "Level \(progress.level)  \(progress.rank.label)"
        tableView.reloadData()
        view.setNeedsLayout()
    }

    // MARK: Table

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch sections[section] {
        case .progress, .roads, .map: return 1
        case .earned: return 3
        case .cars: return store.cars.count + 1
        case .friends: return 3
        case .ranks: return GarageRank.allCases.count
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch sections[section] {
        case .cars: return "Cars"
        case .friends: return "Friends"
        case .ranks: return "Ranks"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch sections[section] {
        case .earned: return "XP comes from miles, finished drives and roads you haven't driven before. Speed never earns XP."
        case .cars: return "Tap a car to drive it. Swipe it to rename or remove it."
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = indexPath.row
        switch sections[indexPath.section] {
        case .progress: return ProgressCell(progress)
        case .earned:
            let metric = Preferences.metric
            let rows = [
                ("Distance", UnitFormatter.distance(progress.miles * 1609.344, metric: metric)),
                ("Drives", "\(progress.drives)"),
                ("New roads", UnitFormatter.distance(progress.newRoadMiles * 1609.344, metric: metric))
            ]
            return plain(rows[row].0, rows[row].1)
        case .roads:
            let book = RoadBookStore.shared.book
            let cell = plain("Road Book", book.roads.isEmpty ? "Every road you drive" : RoadText.count(book.roads.count, "road"))
            cell.imageView?.image = UIImage(systemName: "book.fill")
            cell.imageView?.tintColor = Theme.accent
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
            return cell
        case .friends:
            let count = FriendBinder.shared.cards.count
            let rows = [
                ("Swap cards", nil, "qrcode"),
                ("Binder", count == 0 ? "No cards yet" : RoadText.count(count, "card"), "rectangle.stack.person.crop.fill"),
                ("My card", nil, "paintbrush.fill")
            ]
            let cell = plain(rows[row].0, rows[row].1)
            cell.imageView?.image = UIImage(systemName: rows[row].2)
            cell.imageView?.tintColor = Theme.accent
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
            return cell
        case .cars where row < store.cars.count:
            let other = store.cars[row]
            let cell = plain(other.name, "Level \(store.progress(of: other).level)")
            cell.imageView?.image = store.picture(of: other)?.thumbnail(CGSize(width: 64, height: 40))
            cell.accessoryType = other.id == car?.id ? .checkmark : .none
            cell.selectionStyle = .default
            return cell
        case .cars:
            let cell = plain("Add a car", nil)
            cell.textLabel?.textColor = Theme.accent
            cell.selectionStyle = .default
            return cell
        case .map:
            let cell = plain("Show my car on the map", nil)
            let toggle = UISwitch()
            toggle.onTintColor = Theme.accent
            toggle.isOn = store.showsCarOnMap
            toggle.addTarget(self, action: #selector(toggledMap), for: .valueChanged)
            cell.accessoryView = toggle
            return cell
        case .ranks:
            let step = GarageRank.allCases[row]
            let isReached = progress.level >= step.fromLevel
            let cell = plain(step.label, "Level \(step.fromLevel)")
            cell.textLabel?.textColor = isReached ? .label : .secondaryLabel
            cell.imageView?.image = UIImage(systemName: isReached ? "checkmark.seal.fill" : "lock.fill")
            cell.imageView?.tintColor = isReached ? Theme.accent : .tertiaryLabel
            return cell
        }
    }

    private func plain(_ title: String, _ value: String?) -> UITableViewCell {
        let cell = RowCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.text = title
        cell.detailTextLabel?.text = value
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if sections[indexPath.section] == .roads {
            navigationController?.pushViewController(RoadBookViewController(), animated: true)
        }
        if sections[indexPath.section] == .friends {
            let screens: [() -> UIViewController] = [{ SwapViewController() }, { BinderViewController() }, { CardLookViewController() }]
            navigationController?.pushViewController(screens[indexPath.row](), animated: true)
        }
        guard sections[indexPath.section] == .cars else { return }
        guard indexPath.row < store.cars.count else {
            addCar()
            return
        }
        guard !DriveSession.shared.isDriving else {
            showAlert("A drive is running", "End it before changing cars.")
            return
        }
        store.drive(store.cars[indexPath.row])
        UISelectionFeedbackGenerator().selectionChanged()
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        sections[indexPath.section] == .cars && indexPath.row < store.cars.count
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let car = store.cars[indexPath.row]
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            done(false)
            self?.askToRemove(car)
        }
        let rename = UIContextualAction(style: .normal, title: "Rename") { [weak self] _, _, done in
            done(true)
            self?.rename(car)
        }
        let swipe = UISwipeActionsConfiguration(actions: [remove, rename])
        swipe.performsFirstActionWithFullSwipe = false
        return swipe
    }

    override func tableView(
        _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard sections[indexPath.section] == .cars, indexPath.row < store.cars.count else { return nil }
        let car = store.cars[indexPath.row]
        return .menu([
            UIAction("Rename", "pencil") { [weak self] in self?.rename(car) },
            UIAction("Remove", "trash", destructive: true) { [weak self] in self?.askToRemove(car) }
        ])
    }

    private func askToRemove(_ car: GarageCar) {
        confirm("Remove \(car.name)?", "Its level and XP go with it. Its drives stay in Trips.", button: "Remove") {
            GarageStore.shared.remove(car)
        }
    }

    private func rename(_ car: GarageCar) {
        askForText("Rename this car", value: car.name, button: "Rename") { text in
            var car = car
            car.name = Trip.plainText(text, max: 40)
            GarageStore.shared.update(car)
        }
    }

    // MARK: Actions

    @objc private func toggledMap(_ toggle: UISwitch) { store.showsCarOnMap = toggle.isOn }

    @objc private func customize() {
        present(UINavigationController(rootViewController: CustomizeGarageViewController()), animated: true)
    }

    @objc private func addCar() {
        guard !DriveSession.shared.isDriving else {
            showAlert("A drive is running", "End it before adding a car.")
            return
        }
        present(UINavigationController(rootViewController: AddCarViewController()), animated: true)
    }

    /// Changes the scene behind a ready-made car.
    @objc private func tappedScene() {
        guard var car = car else {
            addCar()
            return
        }
        guard car.preset != nil else { return }
        let menu = UIAlertController(title: "Background", message: nil, preferredStyle: .actionSheet)
        for option in GarageScene.allCases {
            menu.addAction(UIAlertAction(title: option.label, style: .default) { _ in
                car.backgroundKey = option.rawValue
                GarageStore.shared.update(car)
            })
        }
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.sourceView = scene
        menu.popoverPresentationController?.sourceRect = scene.bounds
        present(menu, animated: true)
    }

    private final class ProgressCell: UITableViewCell {
        init(_ progress: GarageProgress) {
            super.init(style: .default, reuseIdentifier: nil)
            selectionStyle = .none
            let level = LevelView()
            level.show(progress)
            contentView.addSubview(level)
            level.pin(to: contentView, insets: UIEdgeInsets(top: 12, left: 16, bottom: 14, right: 16))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    }
}

/// A car's XP and how far it is to the next level.
final class LevelView: UIView {
    private let xp = UILabel.make(Theme.speedFont(size: 24))
    private let toNext = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel)
    private let bar = UIProgressView(progressViewStyle: .default)

    init() {
        super.init(frame: .zero)
        bar.progressTintColor = Theme.accent
        bar.trackTintColor = .tertiarySystemFill
        bar.layer.cornerRadius = 4
        bar.clipsToBounds = true
        bar.heightAnchor.constraint(equalToConstant: 8).isActive = true
        let stack = UIStackView(.vertical, spacing: 8, [
            UIStackView(.horizontal, spacing: 8, alignment: .lastBaseline, [xp, UIView(), toNext]), bar
        ])
        addSubview(stack)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ progress: GarageProgress) {
        xp.text = "\(progress.xp) XP"
        if progress.isAtMaxLevel {
            bar.progress = 1
            toNext.text = "Top level"
        } else {
            bar.progress = Float(progress.xpIntoLevel) / Float(progress.xpForNextLevel)
            toNext.text = "\(progress.xpForNextLevel - progress.xpIntoLevel) XP to level \(progress.level + 1)"
        }
    }
}

extension UIImage {
    /// A small copy that fits a list row.
    func thumbnail(_ box: CGSize) -> UIImage {
        let scale = min(box.width / size.width, box.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: box).image { _ in
            draw(in: CGRect(x: (box.width - fitted.width) / 2, y: (box.height - fitted.height) / 2, width: fitted.width, height: fitted.height))
        }.withRenderingMode(.alwaysOriginal)
    }
}
