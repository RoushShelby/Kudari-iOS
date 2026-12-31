import KudariCore
import UIKit

/// The cars, their levels and what they have earned.
final class GarageViewController: ListViewController {
    private var sections: [GaragePart] = []
    private let store = GarageStore.shared
    private let header = UIView()
    private let cars = CarPager()
    private let photos = PhotoPicker()
    private let name = UILabel.make(Theme.speedFont(size: 34))
    private let rank = UILabel.make(Theme.bodyFont(size: 17, .semibold), Theme.accent)
    private lazy var more = ActionButton(nil, icon: "ellipsis", color: .tertiarySystemFill, textColor: Theme.accent) { [weak self] in self?.tappedScene() }

    private var car: GarageCar? { store.activeCar }
    private var progress: GarageProgress { car.map(store.progress) ?? GarageProgress() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Garage"
        navigationItem.rightBarButtonItem = .round("plus", "Add a car", self, #selector(addCar))
        navigationItem.leftBarButtonItem = .round("slider.horizontal.3", "Choose what the Garage shows", self, #selector(customize))
        cars.onTap = { [weak self] in self?.tappedScene() }
        cars.onPick = { [weak self] in self?.drive($0) }
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.6
        more.accessibilityLabel = "Change the picture"
        more.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let words = UIStackView(.vertical, spacing: 0, [name, rank])
        let title = UIStackView(.horizontal, spacing: 12, alignment: .center, [words, more])
        title.isLayoutMarginsRelativeArrangement = true
        title.layoutMargins = UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)
        let stack = UIStackView(.vertical, spacing: 10, [cars, title])
        header.addSubview(stack)
        stack.pin(to: header, insets: UIEdgeInsets(top: 4, left: 0, bottom: 8, right: 0))
        tableView.tableHeaderView = header

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(reload), name: GarageStore.changed, object: nil)
        center.addObserver(self, selector: #selector(reload), name: RoadBookStore.changed, object: nil)
        center.addObserver(self, selector: #selector(reload), name: FriendBinder.changed, object: nil)
        center.addObserver(self, selector: #selector(reload), name: GroupStore.changed, object: nil)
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
        cars.show(store.cars, active: car?.id)
        more.isHidden = car == nil
        name.text = car?.name ?? "Your garage is empty"
        rank.text = car == nil ? "Add a car to earn XP with every drive." : "Level \(progress.level)  \(progress.rank.label)"
        tableView.reloadData()
        view.setNeedsLayout()
    }

    // MARK: Table

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch sections[section] {
        case .progress, .roads, .map, .earned: return 1
        case .cars: return store.cars.count + 1
        case .friends: return 4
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
        case .cars: return "Tap a car to drive it, or swipe the picture above. Swipe a row to rename or remove a car."
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = indexPath.row
        switch sections[indexPath.section] {
        case .progress: return ProgressCell(progress)
        case .earned:
            let metric = Preferences.metric
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            let stats = StatsRow([
                ("Distance", UnitFormatter.distance(progress.miles * 1609.344, metric: metric)),
                (progress.drives == 1 ? "Drive" : "Drives", "\(progress.drives)"),
                ("New roads", UnitFormatter.distance(progress.newRoadMiles * 1609.344, metric: metric))
            ])
            cell.contentView.addSubview(stats)
            stats.pin(to: cell.contentView, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
            return cell
        case .roads:
            let book = RoadBookStore.shared.book
            let cell = plain("Road Book", book.roads.isEmpty ? "Every road you drive" : RoadText.count(book.roads.count, "road"))
            cell.imageView?.image = UIImage.tile("book.fill", .systemBlue)
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
            return cell
        case .friends:
            let count = FriendBinder.shared.cards.count, groups = GroupStore.shared.groups.count
            let rows = [
                ("Swap cards", nil, "qrcode", UIColor.systemGray),
                ("Binder", count == 0 ? "No cards yet" : RoadText.count(count, "card"), "rectangle.stack.person.crop.fill", .systemPurple),
                ("Groups", groups == 0 ? nil : "\(groups)", "person.3.fill", .systemGreen),
                ("My card", nil, "paintbrush.fill", Theme.accent)
            ]
            let cell = plain(rows[row].0, rows[row].1)
            cell.imageView?.image = UIImage.tile(rows[row].2, rows[row].3)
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
            let screens: [() -> UIViewController] = [
                { SwapViewController() }, { BinderViewController() }, { GroupsViewController() }, { CardLookViewController() }
            ]
            navigationController?.pushViewController(screens[indexPath.row](), animated: true)
        }
        guard sections[indexPath.section] == .cars else { return }
        guard indexPath.row < store.cars.count else {
            addCar()
            return
        }
        drive(store.cars[indexPath.row])
    }

    private func drive(_ car: GarageCar) {
        guard !DriveSession.shared.isDriving else {
            showAlert("A drive is running", "End it before changing cars.")
            reload()
            return
        }
        guard car.id != store.activeCar?.id else { return }
        store.drive(car)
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

    /// What the car's picture shows: chibi or real, and the scene behind it.
    @objc private func tappedScene() {
        guard let car = car else {
            addCar()
            return
        }
        let menu = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        func add(_ title: String, _ style: UIAlertAction.Style = .default, _ work: @escaping () -> Void) {
            menu.addAction(UIAlertAction(title: title, style: style) { _ in work() })
        }
        func change(_ edit: (inout GarageCar) -> Void) {
            var car = car
            edit(&car)
            store.update(car)
        }
        let hasPhoto = store.photo(of: car) != nil, hasChibi = store.chibi(of: car) != nil
        if car.photoFirst {
            add(hasChibi ? "Show the Chibi Car" : "Add a Chibi Car\u{2026}") { hasChibi ? change { $0.photoFirst = false } : self.changeChibi(car) }
            add("Change the Photo\u{2026}") { self.pickPhoto(for: car) }
            add(car.sharesPhoto ? "Stop Showing Friends the Photo" : "Show Friends the Photo\u{2026}") {
                guard !car.sharesPhoto else { return change { $0.sharesPhoto = false } }
                self.askToSharePhoto(car)
            }
        } else {
            add("Change the Chibi Car\u{2026}") { self.changeChibi(car) }
            add("Background\u{2026}") { self.pickBackground(for: car) }
            add(hasPhoto ? "Show the Real Photo" : "Add a Real Photo\u{2026}") { hasPhoto ? change { $0.photoFirst = true } : self.pickPhoto(for: car) }
            if hasPhoto { add("Delete the Real Photo", .destructive) { self.store.removePhoto(of: car) } }
        }
        add("Cancel", .cancel) {}
        present(menu)
    }

    private func present(_ menu: UIAlertController) {
        menu.popoverPresentationController?.sourceView = cars
        menu.popoverPresentationController?.sourceRect = cars.bounds
        present(menu, animated: true)
    }

    private func pickBackground(for car: GarageCar) {
        let menu = UIAlertController(title: "Background", message: nil, preferredStyle: .actionSheet)
        for option in GarageScene.allCases {
            menu.addAction(UIAlertAction(title: option.label, style: .default) { _ in
                var car = car
                car.backgroundKey = option.rawValue
                GarageStore.shared.update(car)
            })
        }
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(menu)
    }

    private func changeChibi(_ car: GarageCar) {
        present(UINavigationController(rootViewController: AddCarViewController(changing: car)), animated: true)
    }

    private func pickPhoto(for car: GarageCar) {
        photos.pick(from: self) { photo in
            var car = car
            car.photoFirst = true
            GarageStore.shared.update(car, photo: photo.sceneSized())
        }
    }

    private func askToSharePhoto(_ car: GarageCar) {
        let ask = UIAlertController(
            title: "Show friends your real photo?",
            message: "They get a copy with your card and keep it. Check that you're okay with the license plate and anyone in the photo being seen.",
            preferredStyle: .alert
        )
        ask.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        ask.addAction(UIAlertAction(title: "Show It", style: .default) { _ in
            var car = car
            car.sharesPhoto = true
            GarageStore.shared.update(car)
        })
        present(ask, animated: true)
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

/// The cars side by side. Swiping to one drives it.
final class CarPager: UIView, UIScrollViewDelegate {
    var onTap: (() -> Void)?
    var onPick: ((GarageCar) -> Void)?
    private let scroll = UIScrollView()
    private let dots = UIPageControl()
    private var cars: [GarageCar] = []
    private var pages: [GarageSceneView] = []
    private var active = 0
    private lazy var dotsHeight = dots.heightAnchor.constraint(equalToConstant: 22)
    private static let gap: CGFloat = 10
    private static let edge: CGFloat = 16

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        // Narrower than the screen, so the next car peeks in at the side.
        scroll.clipsToBounds = false
        scroll.isPagingEnabled = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.delegate = self
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        dots.hidesForSinglePage = true
        dots.isUserInteractionEnabled = false
        dots.pageIndicatorTintColor = .tertiaryLabel
        dots.currentPageIndicatorTintColor = Theme.accent
        [scroll, dots].forEach {
            addSubview($0)
            $0.translatesAutoresizingMaskIntoConstraints = false
        }
        let height = scroll.heightAnchor.constraint(equalTo: widthAnchor, multiplier: 9 / 16, constant: -2 * CarPager.edge * 9 / 16)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: CarPager.edge),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: CarPager.gap - CarPager.edge), height,
            dots.topAnchor.constraint(equalTo: scroll.bottomAnchor), dots.centerXAnchor.constraint(equalTo: centerXAnchor),
            dotsHeight, dots.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ new: [GarageCar], active id: String?) {
        cars = new
        active = new.firstIndex { $0.id == id } ?? 0
        let count = max(1, new.count)
        while pages.count > count { pages.removeLast().removeFromSuperview() }
        while pages.count < count {
            let page = GarageSceneView()
            pages.append(page)
            scroll.addSubview(page)
        }
        if new.isEmpty { pages[0].show(nil) }
        for (page, car) in zip(pages, new) { page.show(car) }
        dots.numberOfPages = new.count
        dots.currentPage = active
        dotsHeight.constant = new.count > 1 ? 22 : 0
        // A pager in motion is left alone; it ends on the picked car anyway.
        if !scroll.isDragging, !scroll.isDecelerating { place(animated: window != nil) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = scroll.bounds.width - CarPager.gap
        guard width > 0, pages.first?.frame.width != width || scroll.contentSize.width != scroll.bounds.width * CGFloat(pages.count) else { return }
        layoutPages()
        place(animated: false)
    }

    private func layoutPages() {
        for (i, page) in pages.enumerated() {
            page.frame = CGRect(x: CGFloat(i) * scroll.bounds.width, y: 0, width: scroll.bounds.width - CarPager.gap, height: scroll.bounds.height)
        }
        scroll.contentSize = CGSize(width: scroll.bounds.width * CGFloat(pages.count), height: scroll.bounds.height)
    }

    private func place(animated: Bool) {
        guard scroll.bounds.width > 0 else { return }
        layoutPages()
        let at = CGPoint(x: CGFloat(active) * scroll.bounds.width, y: 0)
        if scroll.contentOffset != at { scroll.setContentOffset(at, animated: animated) }
    }

    // The sides of the screen, where the next car peeks in, can be dragged too.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        bounds.contains(point) && !isHidden ? super.hitTest(point, with: event) == self ? scroll : super.hitTest(point, with: event) : nil
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scroll.isDragging || scroll.isDecelerating, scroll.bounds.width > 0 else { return }
        dots.currentPage = Int((scroll.contentOffset.x / scroll.bounds.width).rounded())
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { settle() } }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle() }

    private func settle() {
        let page = Int((scroll.contentOffset.x / max(1, scroll.bounds.width)).rounded())
        guard cars.indices.contains(page), page != active else { return }
        onPick?(cars[page])
    }

    @objc private func tapped() { onTap?() }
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
        xp.text = "\(UnitFormatter.count(progress.xp)) XP"
        if progress.isAtMaxLevel {
            bar.progress = 1
            toNext.text = "Top level"
        } else {
            bar.progress = Float(progress.xpIntoLevel) / Float(progress.xpForNextLevel)
            toNext.text = "\(UnitFormatter.count(progress.xpForNextLevel - progress.xpIntoLevel)) XP to level \(progress.level + 1)"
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
