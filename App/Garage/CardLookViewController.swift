import KudariCore
import UIKit

/// How the driver's own card looks, and what it tells friends.
final class CardLookViewController: ListViewController {
    private enum Section: Int, CaseIterable { case name, stats, color, finish }

    private let preview = FriendCardView()
    private let back = CardBackView()
    private let flipper = UIView()
    private let header = UIView()
    private var style = Preferences.cardStyle
    private var level: Int { GarageStore.shared.activeCar.map { GarageStore.shared.progress(of: $0).level } ?? 1 }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "My card"
        navigationItem.largeTitleDisplayMode = .never
        flipper.addSubview(preview)
        flipper.addSubview(back)
        preview.pin(to: flipper)
        back.pin(to: flipper)
        back.isHidden = true
        flipper.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(flip)))
        let hint = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel, lines: 0)
        hint.text = "Tap the card to turn it over."
        hint.textAlignment = .center
        let stack = UIStackView(.vertical, spacing: 10, [flipper, hint])
        header.addSubview(stack)
        stack.pin(to: header, insets: UIEdgeInsets(top: 16, left: 20, bottom: 8, right: 20))
        tableView.tableHeaderView = header
        // Rows can be dragged into the order the card shows them in.
        tableView.isEditing = true
        tableView.allowsSelectionDuringEditing = true
        refresh()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = header.systemLayoutSizeFitting(
            CGSize(width: tableView.bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
        if header.frame.size != CGSize(width: tableView.bounds.width, height: size.height) {
            header.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: size.height)
            tableView.tableHeaderView = header
        }
    }

    private func refresh() {
        guard let car = GarageStore.shared.activeCar else { return }
        let card = FriendCard(car, GarageStore.shared.progress(of: car), driver: Preferences.driverName, style: style, photo: nil)
        let garage = GarageStore.shared
        // As friends see it: the photo of the real car only when it is shared.
        let photo = car.photoFirst && car.sharesPhoto ? garage.photo(of: car) : nil
        preview.show(card, photo: photo, art: car.preset == nil && photo == nil ? garage.chibi(of: car) : nil)
        back.accent = UIColor(rgb: card.accentRgb ?? card.rarity.rgb)
        back.lines = backLines(car)
        view.setNeedsLayout()
    }

    /// Who drives the car, how far it has come and since when.
    private func backLines(_ car: GarageCar) -> [String] {
        let miles = GarageStore.shared.progress(of: car).miles
        let first = TripStore.shared.summaries.filter { $0.vehicleId == car.id }.map { $0.createdAtMs }.min() ?? car.createdAtMs
        let month = DateFormatter()
        month.setLocalizedDateFormatFromTemplate("MMMyyyy")
        let since = month.string(from: Date(timeIntervalSince1970: Double(min(first, car.createdAtMs)) / 1000))
        let distance = UnitFormatter.distance(miles * 1609.344, metric: Preferences.metric)
        return [Preferences.driverName, "\(distance) \u{00B7} driving since \(since)"].filter { !$0.isEmpty }
    }

    @objc func flip() {
        let showsBack = back.isHidden
        let turn: UIView.AnimationOptions = UIAccessibility.isReduceMotionEnabled
            ? .transitionCrossDissolve : showsBack ? .transitionFlipFromRight : .transitionFlipFromLeft
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        UIView.transition(with: flipper, duration: 0.5, options: [turn, .curveEaseInOut], animations: {
            self.back.isHidden = !showsBack
            self.preview.isHidden = showsBack
        })
    }

    private func change(_ edit: (inout CardStyle) -> Void) {
        edit(&style)
        Preferences.cardStyle = style
        tableView.reloadData()
        refresh()
    }

    /// The shown numbers in their order, then the ones left out.
    private var stats: [CardStat] { style.stats + CardStat.allCases.filter { !style.stats.contains($0) } }

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .stats: return stats.count
        case .color: return ShareLook.Tint.allCases.count + 1
        case .finish: return CardFinish.allCases.count + 1
        default: return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        ["Name", "Numbers", "Color", "Finish"][section]
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .name: return "Friends see only what is on the card. Where and when you drive is never part of it."
        case .stats: return "Tap to show or hide. Drag to change the order."
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = indexPath.row
        let cell = RowCell(style: .value1, reuseIdentifier: nil)
        cell.tintColor = Theme.accent
        func check(_ text: String, _ on: Bool) {
            cell.textLabel?.text = text
            cell.accessoryType = on ? .checkmark : .none
            cell.editingAccessoryType = cell.accessoryType
        }
        switch Section(rawValue: indexPath.section) {
        case .stats: check(stats[row].label, style.stats.contains(stats[row]))
        case .color:
            let tint = row == 0 ? nil : ShareLook.Tint.allCases[row - 1]
            check(tint?.rawValue.capitalized ?? "From its rarity", rgb(tint) == style.accentRgb)
            cell.imageView?.image = UIImage(systemName: tint == nil ? "star.circle.fill" : "circle.fill")
            cell.imageView?.tintColor = tint?.color(dark: true) ?? UIColor(rgb: CardRarity.at(level: level).rgb)
        case .finish:
            let finish = row == 0 ? nil : CardFinish.allCases[row - 1]
            check(finish?.label ?? "Best unlocked", finish == style.finish)
            if let from = finish?.fromLevel, level < from {
                cell.textLabel?.textColor = .secondaryLabel
                cell.detailTextLabel?.text = "Level \(from)"
            }
        default:
            check(Preferences.driverName.isEmpty ? "Add your name" : Preferences.driverName, false)
            if Preferences.driverName.isEmpty { cell.textLabel?.textColor = Theme.accent }
        }
        return cell
    }

    private func rgb(_ tint: ShareLook.Tint?) -> UInt32? { tint?.rgb(dark: true) }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = indexPath.row
        switch Section(rawValue: indexPath.section) {
        case .stats:
            let stat = stats[row]
            change { if $0.stats.contains(stat) { $0.stats.removeAll { $0 == stat } } else { $0.stats.append(stat) } }
        case .color: change { $0.accentRgb = row == 0 ? nil : rgb(ShareLook.Tint.allCases[row - 1]) }
        case .finish:
            let finish = row == 0 ? nil : CardFinish.allCases[row - 1]
            guard level >= finish?.fromLevel ?? 1 else {
                showAlert("Not unlocked yet", "This car gets it at level \(finish?.fromLevel ?? 1).")
                return
            }
            change { $0.finish = finish }
        default: askForName()
        }
    }

    private func askForName() {
        let alert = UIAlertController(title: "Name on your card", message: "Leave it empty to stay unnamed.", preferredStyle: .alert)
        alert.addTextField {
            $0.text = Preferences.driverName
            $0.autocapitalizationType = .words
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
            Preferences.driverName = FriendCard.cleanDriver(alert?.textFields?.first?.text ?? "")
            self?.tableView.reloadData()
            self?.refresh()
        })
        present(alert, animated: true)
    }

    // MARK: Order

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle { .none }
    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool { false }

    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        Section(rawValue: indexPath.section) == .stats && indexPath.row < style.stats.count
    }

    override func tableView(
        _ tableView: UITableView, targetIndexPathForMoveFromRowAt from: IndexPath, toProposedIndexPath to: IndexPath
    ) -> IndexPath {
        let last = style.stats.count - 1
        if to.section != from.section { return IndexPath(row: to.section < from.section ? 0 : last, section: from.section) }
        return IndexPath(row: min(to.row, last), section: from.section)
    }

    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        style.stats.insert(style.stats.remove(at: from.row), at: to.row)
        Preferences.cardStyle = style
        refresh()
    }
}

/// Which parts the Garage shows, and in which order.
final class CustomizeGarageViewController: ListViewController {
    private var parts = Preferences.garageOrder

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Your Garage"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        tableView.isEditing = true
        tableView.allowsSelectionDuringEditing = true
    }

    @objc private func close() { dismiss(animated: true) }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { parts.count }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Tap to show or hide. Drag to change the order."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let part = parts[indexPath.row]
        let isShown = !Preferences.hiddenGarageParts.contains(part)
        let cell = RowCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = part.label
        cell.textLabel?.textColor = isShown ? .label : .secondaryLabel
        cell.imageView?.image = UIImage(systemName: !part.canHide ? "lock.fill" : isShown ? "eye.fill" : "eye.slash")
        cell.imageView?.tintColor = isShown && part.canHide ? Theme.accent : .tertiaryLabel
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let part = parts[indexPath.row]
        guard part.canHide else { return }
        var hidden = Preferences.hiddenGarageParts
        if hidden.remove(part) == nil { hidden.insert(part) }
        Preferences.hiddenGarageParts = hidden
        tableView.reloadRows(at: [indexPath], with: .fade)
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle { .none }
    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool { false }

    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        parts.insert(parts.remove(at: from.row), at: to.row)
        Preferences.garageOrder = parts
    }
}
