import KudariCore
import UIKit

/// The driver's crews, and the ways into one.
final class CrewsViewController: ListViewController {
    private var crews: [JoinedCrew] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Crews"
        navigationItem.largeTitleDisplayMode = .never
        CrewStore.shared.refresh()
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: CrewStore.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        crews = CrewStore.shared.crews
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { crews.isEmpty ? 1 : 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 2 : crews.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { section == 1 ? "Your crews" : nil }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        return "A crew is your group of friends. They join by scanning its code, face to face and without internet. Where you are and where you drive are never shared."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = RowCell(style: indexPath.section == 0 ? .default : .subtitle, reuseIdentifier: nil)
        cell.accessoryType = .disclosureIndicator
        if indexPath.section == 0 {
            let isNew = indexPath.row == 0
            cell.textLabel?.text = isNew ? "Start a crew" : "Scan a crew code"
            cell.imageView?.image = UIImage.tile(isNew ? "plus" : "qrcode.viewfinder", isNew ? Theme.accent : .systemGray)
        } else {
            let crew = crews[indexPath.row]
            cell.textLabel?.text = crew.crew.name
            cell.textLabel?.font = Theme.bodyFont(size: 17, .semibold)
            cell.detailTextLabel?.text = RoadText.count(crew.crew.members.count, "driver")
                + (crew.others.isEmpty ? "" : ": you, " + CrewText.names(crew.others))
            cell.detailTextLabel?.numberOfLines = 1
            cell.imageView?.image = CrewText.badge(crew.crew.name, crew.crew.colorRgb, size: 42)
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let next: UIViewController
        switch (indexPath.section, indexPath.row) {
        case (0, 0): next = CrewFormViewController()
        case (0, _): next = CrewCodeViewController(nil)
        default: next = CrewViewController(crews[indexPath.row].crew.id)
        }
        navigationController?.pushViewController(next, animated: true)
    }
}

enum CrewText {
    static func name(_ member: CrewMember) -> String { member.name.isEmpty ? "Driver" : member.name }
    static func names(_ members: [CrewMember]) -> String { members.map(name).joined(separator: ", ") }

    /// The first letters of a crew's name on its color.
    static func badge(_ name: String, _ rgb: UInt32, size: CGFloat) -> UIImage {
        let words = name.split(separator: " ").prefix(2), letters = words.compactMap { $0.first.map(String.init) }.joined().uppercased()
        func light(_ shift: UInt32) -> Double { pow(Double(rgb >> shift & 0xFF) / 255, 2.2) }
        let isLight = 0.2126 * light(16) + 0.7152 * light(8) + 0.0722 * light(0) > 0.2
        let text = NSAttributedString(string: letters.isEmpty ? "?" : letters, attributes: [
            .font: Theme.speedFont(size: size * 0.5), .foregroundColor: isLight ? UIColor(rgb: 0x09090B) : .white
        ])
        let box = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: box.size).image { _ in
            UIColor(rgb: rgb).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: size * 0.26).fill()
            let room = text.size()
            text.draw(at: CGPoint(x: (size - room.width) / 2, y: (size - room.height) / 2))
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// One crew and its drivers. Their cars come from the cards in the binder, the highest level first.
final class CrewViewController: ListViewController {
    private struct Row {
        let member: CrewMember
        let isMe: Bool
        let card: FriendCard?
    }

    private let id: String
    private var rows: [Row] = []

    init(_ id: String) {
        self.id = id
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = .round("trash", "Leave this crew", self, #selector(leave))
        CrewStore.shared.refresh()
        for name in [CrewStore.changed, FriendBinder.changed] {
            NotificationCenter.default.addObserver(self, selector: #selector(reload), name: name, object: nil)
        }
        reload()
    }

    @objc private func reload() {
        guard let crew = CrewStore.shared.crew(id) else { return }
        title = crew.crew.name
        let garage = GarageStore.shared
        let mine = garage.activeCar.map {
            FriendCard($0, garage.progress(of: $0), driver: Preferences.driverName, style: Preferences.cardStyle, photo: nil)
        }
        let cards = Dictionary(FriendBinder.shared.cards.compactMap { $0.card }.map { (Crew.carKey($0.id), $0) }) { first, _ in first }
        rows = crew.crew.members.map { Row(member: $0, isMe: $0.id == crew.me, card: $0.id == crew.me ? mine : cards[$0.carKey]) }
            .sorted { a, b in
                let levels = (a.card?.level ?? 0, b.card?.level ?? 0)
                return levels.0 != levels.1 ? levels.0 > levels.1 : a.member.name.localizedCaseInsensitiveCompare(b.member.name) == .orderedAscending
            }
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 2 ? rows.count : 1 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { section == 2 ? "Drivers" : nil }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 1: return rows.count == 1
            ? "Just you so far. Let a friend scan the crew code."
            : "Scan each other's crew codes to bring both lists up to date. Each scan updates only the phone that scans."
        case 2: return rows.contains { !$0.isMe && $0.card == nil } ? "Swap cards with a driver to collect their car." : nil
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch indexPath.section {
        case 0:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            let others = rows.filter { !$0.isMe }, collected = others.filter { $0.card != nil }.count
            let stats = StatsRow([
                (rows.count == 1 ? "Driver" : "Drivers", "\(rows.count)"),
                ("Cards collected", others.isEmpty ? "0" : "\(collected) of \(others.count)"),
                ("Top level", rows.first?.card.map { "\($0.level)" } ?? "-")
            ])
            cell.contentView.addSubview(stats)
            stats.pin(to: cell.contentView, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
            return cell
        case 1:
            let cell = RowCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "Show or scan a crew code"
            cell.imageView?.image = UIImage.tile("qrcode", Theme.accent)
            cell.accessoryType = .disclosureIndicator
            return cell
        default:
            let row = rows[indexPath.row]
            let cell = RowCell(style: .subtitle, reuseIdentifier: nil)
            cell.textLabel?.text = CrewText.name(row.member) + (row.isMe ? " (you)" : "")
            cell.textLabel?.font = Theme.bodyFont(size: 17, .semibold)
            cell.detailTextLabel?.text = row.card.map { "\($0.carName), \($0.rank.label)" }
                ?? (row.isMe ? "No car in your Garage yet" : "Swap cards to see their car")
            let missing = UIImage(systemName: "car.fill")?.withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal)
            cell.imageView?.image = (picture(of: row) ?? missing)?.thumbnail(CGSize(width: 76, height: 48))
            if let card = row.card {
                let level = UILabel.make(Theme.speedFont(size: 20))
                level.text = "Lv \(card.level)"
                level.sizeToFit()
                cell.accessoryView = level
            } else {
                cell.accessoryType = .disclosureIndicator
            }
            return cell
        }
    }

    private func picture(of row: Row) -> UIImage? {
        guard let card = row.card else { return nil }
        if row.isMe { return GarageStore.shared.activeCar.flatMap(GarageStore.shared.picture) }
        // A card with a photo of the real car has no car in front of it.
        return FriendBinder.shared.cutOut(of: card) ?? card.preset.flatMap { UIImage(named: "\($0.key).png") }
            ?? FriendBinder.shared.picture(card.scene, of: card)
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section > 0 else { return }
        var next: UIViewController = CrewCodeViewController(id)
        if indexPath.section == 2 {
            let row = rows[indexPath.row]
            if row.isMe {
                guard row.card != nil else { return }
                next = CardLookViewController()
            } else if let card = row.card {
                next = CardViewController(card, FriendBinder.shared.card(card.id))
            } else {
                next = SwapViewController(scanning: true)
            }
        }
        navigationController?.pushViewController(next, animated: true)
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 2 && !rows[indexPath.row].isMe
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let member = rows[indexPath.row].member
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            done(false)
            self?.confirm(
                "Remove \(CrewText.name(member))?", "This only changes your own list. They come back if you scan their crew code.", button: "Remove"
            ) {
                guard let self = self else { return }
                CrewStore.shared.remove(member.id, from: self.id)
            }
        }
        let swipe = UISwipeActionsConfiguration(actions: [remove])
        swipe.performsFirstActionWithFullSwipe = false
        return swipe
    }

    @objc private func leave() {
        confirm(
            "Leave \(title ?? "this crew")?",
            "The crew goes off this phone. The others still see your name until they remove you. To come back, scan a crew code from someone in it.",
            button: "Leave"
        ) { [weak self] in
            guard let self = self else { return }
            self.navigationController?.popViewController(animated: true)
            CrewStore.shared.leave(self.id)
        }
    }
}

/// Starts a crew, or joins one that was scanned. Nobody joins without tapping the button here.
final class CrewFormViewController: UIViewController {
    private let scan: CrewScan?
    private var color: UInt32
    private let badge = UIImageView()
    private let name = UITextField()
    private let driver = UITextField()
    private var dots: [ColorDot] = []
    private lazy var button = ActionButton(scan == nil ? "Start crew" : "Join crew", icon: scan == nil ? "flag.fill" : "person.badge.plus") { [weak self] in
        self?.go()
    }

    init(joining scan: CrewScan? = nil) {
        self.scan = scan
        color = scan?.crew.colorRgb ?? Crew.colors[CrewStore.shared.crews.count % Crew.colors.count]
        super.init(nibName: nil, bundle: nil)
        title = scan == nil ? "Start a crew" : "Join a crew"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground
        badge.contentMode = .center
        for (field, hint) in [(name, "Crew name"), (driver, "Your name")] {
            field.style()
            field.placeholder = hint
            field.accessibilityLabel = hint
            field.autocapitalizationType = .words
            field.returnKeyType = .done
            field.addTarget(field, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
            field.addTarget(self, action: #selector(refresh), for: .editingChanged)
        }
        driver.text = Preferences.driverName
        let note = UILabel.make(Theme.bodyFont(size: 15), .secondaryLabel, lines: 0)
        note.textAlignment = .center
        note.text = "Everyone in the crew sees your name. It is also the name on your car cards."

        let parts: [UIView]
        if let scan = scan {
            let heading = UILabel.make(Theme.bodyFont(size: 22, .bold), lines: 0)
            heading.text = scan.crew.name
            let who = UILabel.make(Theme.bodyFont(size: 16), .secondaryLabel, lines: 0)
            who.text = RoadText.count(scan.crew.members.count, "driver")
                + (scan.crew.members.isEmpty ? "" : ": " + CrewText.names(scan.crew.members))
            [heading, who].forEach { $0.textAlignment = .center }
            let isOpen = CrewStore.shared.book.canJoin(scan.crew)
            if !isOpen { note.text = "This crew is full. A crew has up to \(Crew.maxMembers) drivers." }
            parts = [badge, heading, who] + (isOpen ? [driver, button, note] : [note])
        } else {
            dots = Crew.colors.enumerated().map { i, rgb in
                let dot = ColorDot(rgb, label: "Color \(i + 1)")
                dot.addTarget(self, action: #selector(picked), for: .touchUpInside)
                return dot
            }
            let row = UIStackView(.horizontal, spacing: 0, dots)
            row.distribution = .equalSpacing
            parts = [badge, name, row, driver, button, note]
        }
        let stack = UIStackView(.vertical, spacing: 14, parts)
        stack.setCustomSpacing(20, after: badge)
        stack.setCustomSpacing(22, after: driver)
        let scroll = UIScrollView()
        scroll.keyboardDismissMode = .onDrag
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.pin(to: scroll, insets: UIEdgeInsets(top: 24, left: 20, bottom: 24, right: 20))
        stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -40).isActive = true
        refresh()
    }

    @objc private func picked(_ dot: ColorDot) {
        UISelectionFeedbackGenerator().selectionChanged()
        color = dot.rgb
        refresh()
    }

    @objc private func refresh() {
        badge.image = CrewText.badge(scan?.crew.name ?? name.text ?? "", color, size: 84)
        dots.forEach { $0.isSelected = $0.rgb == color }
        let isReady = !FriendCard.cleanDriver(driver.text ?? "").isEmpty && (scan != nil || !Crew.cleanName(name.text ?? "").isEmpty)
        button.isEnabled = isReady
        button.alpha = isReady ? 1 : 0.4
    }

    private func go() {
        Preferences.driverName = FriendCard.cleanDriver(driver.text ?? "")
        let joined = scan.map(CrewStore.shared.join) ?? CrewStore.shared.start(name.text ?? "", colorRgb: color)
        guard let crew = joined, let navigation = navigationController else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // Back goes to the crew, not to this form.
        var screens = Array(navigation.viewControllers.prefix { !($0 is CrewViewController) && $0 !== self })
        screens.append(CrewViewController(crew.crew.id))
        if scan != nil { screens.append(CrewCodeViewController(crew.crew.id, joinedFrom: host)) }
        navigation.setViewControllers(screens, animated: true)
    }

    /// The driver who showed the code.
    private var host: String {
        scan.flatMap { scan in scan.crew.members.first { $0.id == scan.from }?.name }.flatMap { $0.isEmpty ? nil : $0 } ?? "Your friend"
    }
}

/// A color to pick, with a ring around the picked one. It takes taps on 44 points.
private final class ColorDot: UIControl {
    let rgb: UInt32
    private let ring = UIView()

    init(_ rgb: UInt32, label: String) {
        self.rgb = rgb
        super.init(frame: .zero)
        let dot = UIView()
        for (view, inset) in [(ring, CGFloat(3)), (dot, 8)] {
            view.isUserInteractionEnabled = false
            addSubview(view)
            view.pin(to: self, insets: UIEdgeInsets(top: inset, left: inset, bottom: inset, right: inset))
            view.layer.cornerRadius = 22 - inset
        }
        dot.backgroundColor = UIColor(rgb: rgb)
        ring.layer.borderWidth = 2.5
        size(44, 44)
        isAccessibilityElement = true
        accessibilityLabel = label
        color()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isSelected: Bool {
        didSet {
            ring.isHidden = !isSelected
            accessibilityTraits = isSelected ? [.button, .selected] : .button
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        color()
    }

    private func color() { ring.layer.borderColor = UIColor.label.resolvedColor(with: traitCollection).cgColor }
}

/// Showing a crew's code and scanning one.
final class CrewCodeViewController: CodeViewController {
    private let id: String?
    private let joinedFrom: String?

    /// With nil, to scan a crew that isn't on this phone yet.
    init(_ id: String?, joinedFrom: String? = nil) {
        self.id = id
        self.joinedFrom = joinedFrom
        super.init(id == nil ? "Scan a crew code" : "Crew code", show: "Show the code", scan: "Scan a friend", scanning: id == nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func codesToShow() -> (texts: [String], note: String) {
        guard let id = id else { return ([], "Scan a friend's code to join their crew, or start your own.") }
        CrewStore.shared.refresh()
        guard let crew = CrewStore.shared.crew(id) else { return ([], "This crew is no longer on this phone.") }
        let words: String
        if let friend = joinedFrom {
            words = "You're in! \(friend) can't see you on their list yet. Let them scan this under Garage, Crews, Scan a crew code."
        } else if crew.crew.isFull {
            words = "This crew is full, so only drivers already in it can use the code."
        } else {
            words = "Your friend scans this under Garage, Crews, Scan a crew code. Then scan theirs, so you see them too.\n\nAnyone who scans it can join and sees everyone's name."
        }
        return ([CrewCode.encode(crew.crew, from: crew.me)], words)
    }

    override func scanned(_ scan: FriendCardCode.Scan, _ text: String) {
        guard case .crew(let found) = scan else {
            note.text = "That code is for swapping car cards. Scan it under Swap cards."
            return
        }
        stop()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard let before = CrewStore.shared.crew(found.crew.id) else {
            guard let navigation = navigationController else { return }
            navigation.setViewControllers(navigation.viewControllers.dropLast() + [CrewFormViewController(joining: found)], animated: true)
            return
        }
        let known = Set(before.crew.members.map { $0.id })
        let new = (CrewStore.shared.join(found)?.others ?? []).filter { !known.contains($0.id) }
        note.text = "\(before.crew.name) is up to date." + (new.isEmpty ? "" : " New: \(CrewText.names(new)).")
    }
}
