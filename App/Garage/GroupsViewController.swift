import KudariCore
import UIKit

/// The driver's groups, and the ways into one.
final class GroupsViewController: ListViewController {
    private var groups: [DriverGroup] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Groups"
        navigationItem.largeTitleDisplayMode = .never
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: GroupStore.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        groups = GroupStore.shared.groups
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { groups.isEmpty ? 1 : 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 2 : groups.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { section == 1 ? "Your groups" : nil }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        return "Drivers join by scanning a code, face to face and without internet. Everyone in a group sees the others' names, cars and levels. Where you are and where you drive are never shared."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = RowCell(style: .value1, reuseIdentifier: nil)
        cell.accessoryType = .disclosureIndicator
        if indexPath.section == 0 {
            let isNew = indexPath.row == 0
            cell.textLabel?.text = isNew ? "Start a group" : "Join a group"
            cell.imageView?.image = UIImage.tile(isNew ? "plus" : "qrcode.viewfinder", isNew ? Theme.accent : .systemGray)
        } else {
            let group = groups[indexPath.row]
            cell.textLabel?.text = group.name
            cell.detailTextLabel?.text = RoadText.count(group.drivers.count, "driver")
            cell.imageView?.image = UIImage.tile("person.3.fill", UIColor(rgb: group.colorRgb))
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else {
            navigationController?.pushViewController(GroupViewController(groups[indexPath.row].id), animated: true)
            return
        }
        guard GarageStore.shared.activeCar != nil else {
            showAlert("Add a car first", "Your car stands for you in a group. Add one in the Garage.")
            return
        }
        guard indexPath.row == 0 else {
            navigationController?.pushViewController(GroupCodeViewController(nil), animated: true)
            return
        }
        askForText("Name your group", value: "", button: "Start") { [weak self] name in
            guard let group = GroupStore.shared.create(name) else { return }
            self?.navigationController?.pushViewController(GroupViewController(group.id), animated: true)
        }
    }
}

/// One group: what its cars earned together, and its drivers with the most XP first.
final class GroupViewController: ListViewController {
    private let id: String
    private var drivers: [(member: DriverGroup.Member, card: FriendCard)] = []

    init(_ id: String) {
        self.id = id
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = .round("trash", "Leave this group", self, #selector(leave))
        GroupStore.shared.refresh(id)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: GroupStore.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        guard let group = GroupStore.shared.group(id) else { return }
        title = group.name
        drivers = group.drivers
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 2 ? drivers.count : 1 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { section == 2 ? "Drivers" : nil }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 1: return "Scan each other's codes to add drivers and to see how far everyone has come. Each scan updates only the phone that scans."
        case 2: return drivers.count > 1 ? "Tap a driver to see their card." : nil
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch indexPath.section {
        case 0:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            let stats = StatsRow([
                (drivers.count == 1 ? "Driver" : "Drivers", "\(drivers.count)"),
                ("XP together", UnitFormatter.count(GroupStore.shared.group(id)?.xp ?? 0)),
                ("Top level", "\(drivers.first?.card.level ?? 1)")
            ])
            cell.contentView.addSubview(stats)
            stats.pin(to: cell.contentView, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
            return cell
        case 1:
            let cell = RowCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "Add or update drivers"
            cell.imageView?.image = UIImage.tile("qrcode", Theme.accent)
            cell.accessoryType = .disclosureIndicator
            return cell
        default:
            let (member, card) = drivers[indexPath.row]
            let isMe = member.id == GroupStore.shared.group(id)?.myId
            let cell = RowCell(style: .subtitle, reuseIdentifier: nil)
            cell.textLabel?.text = card.driver.isEmpty ? (isMe ? "You" : card.carName) : card.driver + (isMe ? " (you)" : "")
            cell.textLabel?.font = Theme.bodyFont(size: 17, .semibold)
            cell.detailTextLabel?.text = card.driver.isEmpty && !isMe ? card.rank.label : "\(card.carName), \(card.rank.label)"
            cell.imageView?.image = picture(of: card)?.thumbnail(CGSize(width: 76, height: 48))
            let level = UILabel.make(Theme.speedFont(size: 20))
            level.text = "Lv \(card.level)"
            level.sizeToFit()
            cell.accessoryView = level
            return cell
        }
    }

    /// Group codes carry no pictures, but the binder may have this car's.
    private func picture(of card: FriendCard) -> UIImage? {
        FriendBinder.shared.card(card.id)?.card.flatMap(FriendBinder.shared.cutOut) ?? card.preset.flatMap { UIImage(named: "\($0.key).png") }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch indexPath.section {
        case 1: navigationController?.pushViewController(GroupCodeViewController(id), animated: true)
        case 2:
            let (member, card) = drivers[indexPath.row]
            guard member.id != GroupStore.shared.group(id)?.myId else {
                navigationController?.pushViewController(CardLookViewController(), animated: true)
                return
            }
            let known = FriendBinder.shared.card(card.id)
            navigationController?.pushViewController(CardViewController(known?.card ?? card, known), animated: true)
        default: break
        }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 2 && drivers[indexPath.row].member.id != GroupStore.shared.group(id)?.myId
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let (member, card) = drivers[indexPath.row]
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            done(false)
            self?.confirm(
                "Remove \(card.driver.isEmpty ? card.carName : card.driver)?",
                "They also disappear for drivers who scan your code. They are back once someone scans a newer card from their phone.", button: "Remove"
            ) {
                guard let self = self else { return }
                GroupStore.shared.remove(member, from: self.id)
            }
        }
        let swipe = UISwipeActionsConfiguration(actions: [remove])
        swipe.performsFirstActionWithFullSwipe = false
        return swipe
    }

    @objc private func leave() {
        confirm("Leave this group?", "It goes from this phone. The others keep the card they have of you until they remove it.", button: "Leave") { [weak self] in
            guard let self = self else { return }
            self.navigationController?.popViewController(animated: true)
            GroupStore.shared.delete(self.id)
        }
    }
}

/// Showing a group's code and scanning one.
final class GroupCodeViewController: CodeViewController {
    private var id: String?
    private var receiver = GroupReceiver()
    private var justJoined = false

    /// With nil, to join a group that isn't on this phone yet.
    init(_ id: String?) {
        self.id = id
        super.init(id == nil ? "Join a group" : "Add drivers", show: "Show the code", scan: "Scan a friend", scanning: id == nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func codesToShow() -> (texts: [String], note: String) {
        guard let id = id else { return ([], "Scan a friend's code first to join their group.") }
        GroupStore.shared.refresh(id)
        guard let group = GroupStore.shared.group(id) else { return ([], "This group is no longer on this phone.") }
        let how = "On your friend's phone: Garage, Groups, Join a group. The code keeps changing, so hold still for a moment."
        return (GroupCode.encode(group), justJoined
            ? "You're in \(group.name). Now let your friend scan this, so they see you too."
            : how + " Only show it to people you want in the group.")
    }

    override func scanningStarts() { receiver = GroupReceiver() }

    override func scanned(_ scan: FriendCardCode.Scan, _ text: String) {
        if case .card = scan {
            note.text = "That is a single card. Ask your friend to open the group and tap Add or update drivers."
            return
        }
        guard let state = receiver.accept(scan) else { return }
        note.text = "Getting \(state.name). Keep the camera on the code."
        showProgress(state.have, of: state.total)
        guard let group = state.group else { return }
        stop()
        switch GroupStore.shared.take(group) {
        case .needsCar: note.text = "Add a car to your Garage first. It stands for you in the group."
        case .joined:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            justJoined = true
            id = group.id
            title = "Add drivers"
            // Back goes to the group, not to the list it was joined from.
            if let navigation = navigationController {
                navigation.setViewControllers(navigation.viewControllers.dropLast() + [GroupViewController(group.id), self], animated: false)
            }
            showInstead()
        case .updated(let new):
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            note.text = new == 0 ? "\(state.name) is up to date." : "\(state.name) is up to date, with \(RoadText.count(new, "new driver"))."
        }
    }
}
