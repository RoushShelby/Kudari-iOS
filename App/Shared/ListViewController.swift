import KudariCore
import UIKit

/// A grouped list in Apple's current style: roomy rows, sections with large round corners, and
/// headers as they are written instead of all capitals.
class ListViewController: UITableViewController {
    init() { super.init(style: .insetGrouped) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        ListStyle.prepare(tableView)
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        ListStyle.round(cell, in: tableView, at: indexPath)
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let header = view as? UITableViewHeaderFooterView else { return }
        header.textLabel?.text = tableView.dataSource?.tableView?(tableView, titleForHeaderInSection: section)
        header.textLabel?.font = Theme.bodyFont(size: 16, .semibold)
        header.textLabel?.textColor = .secondaryLabel
    }

    /// Words in the middle of a list that has nothing in it yet.
    func showEmpty(_ icon: String, _ title: String, _ text: String, when isEmpty: Bool) {
        tableView.backgroundView = isEmpty ? EmptyView(icon, title, text) : nil
    }
}

enum ListStyle {
    static func prepare(_ table: UITableView) {
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 56
    }

    /// Draws a row's own background, because iOS 13 can't round a section this much.
    static func round(_ cell: UITableViewCell, in table: UITableView, at path: IndexPath) {
        let isFirst = path.row == 0, isLast = path.row == table.numberOfRows(inSection: path.section) - 1
        var corners: CACornerMask = []
        if isFirst { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
        if isLast { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
        func back(_ color: UIColor) -> UIView {
            let view = UIView()
            view.backgroundColor = color
            view.layer.cornerRadius = corners.isEmpty ? 0 : Theme.corner
            view.layer.cornerCurve = .continuous
            view.layer.maskedCorners = corners
            return view
        }
        cell.backgroundColor = .clear
        cell.backgroundView = back(Theme.card)
        cell.selectedBackgroundView = back(.systemGray4)
    }
}

/// A row at least 52 points high, with text that grows with the text size set in iOS.
class RowCell: UITableViewCell {
    override init(style: CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        textLabel?.font = Theme.bodyFont(size: 17)
        detailTextLabel?.font = Theme.bodyFont(size: style == .subtitle ? 15 : 17)
        for label in [textLabel, detailTextLabel] { label?.adjustsFontForContentSizeCategory = true }
        textLabel?.numberOfLines = 2
        detailTextLabel?.textColor = .secondaryLabel
        if style == .subtitle { detailTextLabel?.numberOfLines = 0 }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func systemLayoutSizeFitting(
        _ target: CGSize, withHorizontalFittingPriority across: UILayoutPriority, verticalFittingPriority down: UILayoutPriority
    ) -> CGSize {
        let size = super.systemLayoutSizeFitting(target, withHorizontalFittingPriority: across, verticalFittingPriority: down)
        return CGSize(width: size.width, height: max(52, size.height))
    }
}

final class EmptyView: UIView {
    init(_ icon: String, _ title: String, _ text: String) {
        super.init(frame: .zero)
        let picture = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 44, weight: .medium)))
        picture.tintColor = .tertiaryLabel
        let heading = UILabel.make(Theme.bodyFont(size: 22, .bold), lines: 0)
        heading.text = title
        let note = UILabel.make(Theme.bodyFont(size: 16), .secondaryLabel, lines: 0)
        note.text = text
        [heading, note].forEach { $0.textAlignment = .center }
        let stack = UIStackView(.vertical, spacing: 8, alignment: .center, [picture, heading, note])
        stack.setCustomSpacing(14, after: picture)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: safeAreaLayoutGuide.centerYAnchor),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.widthAnchor.constraint(equalTo: widthAnchor, constant: -72)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// Pick one of a few options from a list, as in iPhone Settings.
final class ChoiceViewController: ListViewController {
    private let options: [String]
    private let icons: [UIImage?]
    private var picked: Int?
    private let pick: (Int) -> Void

    init(_ title: String, _ options: [String], icons: [UIImage?] = [], picked: Int?, pick: @escaping (Int) -> Void) {
        self.icons = icons
        self.options = options
        self.picked = picked
        self.pick = pick
        super.init()
        self.title = title
        navigationItem.largeTitleDisplayMode = .never
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { options.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = RowCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = options[indexPath.row]
        if indexPath.row < icons.count { cell.imageView?.image = icons[indexPath.row] }
        cell.tintColor = Theme.accent
        cell.accessoryType = indexPath.row == picked ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        UISelectionFeedbackGenerator().selectionChanged()
        picked = indexPath.row
        pick(indexPath.row)
        tableView.reloadData()
    }
}

extension UIContextMenuConfiguration {
    /// The menu that opens when a row is held.
    static func menu(_ actions: [UIAction]) -> UIContextMenuConfiguration {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in UIMenu(title: "", children: actions) }
    }
}

extension UIAction {
    convenience init(_ title: String, _ icon: String, destructive: Bool = false, _ run: @escaping () -> Void) {
        self.init(title: title, image: UIImage(systemName: icon), attributes: destructive ? .destructive : []) { _ in run() }
    }
}

extension UIBarButtonItem {
    /// A round button for the top of a page, as bars have now. The part that takes taps is 44 points.
    static func round(_ icon: String, _ label: String, _ target: Any, _ action: Selector) -> UIBarButtonItem {
        let button = RoundBarButton(type: .custom)
        button.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)), for: .normal)
        button.accessibilityLabel = label
        button.addTarget(target, action: action, for: .touchUpInside)
        button.size(44, 44)
        return UIBarButtonItem(customView: button)
    }
}

private final class RoundBarButton: UIButton {
    private let disc = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        tintColor = Theme.accent
        disc.backgroundColor = Theme.card
        disc.isUserInteractionEnabled = false
        disc.layer.cornerRadius = 19
        disc.layer.shadowOpacity = 0.1
        disc.layer.shadowRadius = 6
        disc.layer.shadowOffset = CGSize(width: 0, height: 2)
        disc.layer.shadowPath = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 38, height: 38)).cgPath
        disc.frame = CGRect(x: 3, y: 3, width: 38, height: 38)
        // From iOS 26 on, the bar draws glass behind its buttons itself.
        if #available(iOS 26, *) { disc.isHidden = true }
        insertSubview(disc, at: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        sendSubviewToBack(disc)
    }

    override var isHighlighted: Bool { didSet { Motion.press(self, isHighlighted) } }
}

extension UIImage {
    /// A white symbol on a small rounded square of color, as in iPhone Settings.
    static func tile(_ symbol: String, _ color: UIColor, size: CGFloat = 30) -> UIImage? {
        let setup = UIImage.SymbolConfiguration(pointSize: size * 0.53, weight: .semibold)
        guard let icon = UIImage(systemName: symbol, withConfiguration: setup)?.withTintColor(.white, renderingMode: .alwaysOriginal) else { return nil }
        let box = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: box.size).image { _ in
            color.setFill()
            UIBezierPath(roundedRect: box, cornerRadius: size * 0.24).fill()
            let fit = min(1, size * 0.72 / max(icon.size.width, icon.size.height))
            let small = CGSize(width: icon.size.width * fit, height: icon.size.height * fit)
            icon.draw(in: CGRect(x: (size - small.width) / 2, y: (size - small.height) / 2, width: small.width, height: small.height))
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// A small drawing of a route, for a list.
final class RouteTile: UIView {
    private let line = CAShapeLayer()
    private let ends = [CAShapeLayer(), CAShapeLayer()]
    private let icon = UIImageView(image: UIImage(systemName: "car.fill"))
    private var parts: [[Stage.Spot]] = []
    private var showsEnds = true

    init(side: CGFloat = 60) {
        super.init(frame: .zero)
        backgroundColor = .tertiarySystemFill
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        line.fillColor = nil
        line.lineWidth = 3.5
        line.lineCap = .round
        line.lineJoin = .round
        line.strokeColor = Theme.accent.cgColor
        layer.addSublayer(line)
        for (end, color) in zip(ends, [UIColor.systemGreen, .systemRed]) {
            end.fillColor = color.cgColor
            layer.addSublayer(end)
        }
        icon.tintColor = .tertiaryLabel
        icon.contentMode = .center
        addSubview(icon)
        icon.pin(to: self)
        size(side, side)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// A drive, with a dot where it starts and one where it ends.
    func show(_ shape: [Stage.Spot]) { show([shape], Theme.accent, ends: true) }

    /// The parts of a road.
    func show(_ new: [[Stage.Spot]], _ color: UIColor, ends: Bool = false) {
        parts = new.filter { $0.count > 1 }
        showsEnds = ends
        // The layer keeps one color, so a color that changes with the look is picked now.
        line.strokeColor = color.resolvedColor(with: traitCollection).cgColor
        icon.isHidden = !parts.isEmpty
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let path = UIBezierPath()
        ends.forEach { $0.path = nil }
        line.path = nil
        guard let first = parts.first?.first, let last = parts.last?.last else { return }
        // Degrees east are shorter than degrees north away from the equator.
        let shrink = cos(first.lat * .pi / 180)
        func flat(_ spot: Stage.Spot) -> CGPoint { CGPoint(x: spot.lng * shrink, y: -spot.lat) }
        let points = parts.joined().map(flat)
        let xs = points.map { $0.x }, ys = points.map { $0.y }
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return }
        let room = bounds.insetBy(dx: 11, dy: 11), scale = room.width / max(right - left, bottom - top, 1e-6)
        func place(_ spot: Stage.Spot) -> CGPoint {
            let at = flat(spot)
            return CGPoint(x: room.midX + (at.x - (left + right) / 2) * scale, y: room.midY + (at.y - (top + bottom) / 2) * scale)
        }
        for part in parts {
            path.move(to: place(part[0]))
            part.dropFirst().forEach { path.addLine(to: place($0)) }
        }
        line.path = path.cgPath
        guard showsEnds else { return }
        for (end, point) in zip(ends, [place(first), place(last)]) {
            end.path = UIBezierPath(arcCenter: point, radius: 3.5, startAngle: 0, endAngle: 2 * .pi, clockwise: true).cgPath
        }
    }
}

/// A row with a route, a title, a line of detail and a number at the end.
final class RouteCell: UITableViewCell {
    let tile = RouteTile()
    let title = UILabel.make(Theme.bodyFont(size: 17, .semibold), lines: 2)
    let detail = UILabel.make(Theme.bodyFont(size: 15), .secondaryLabel, lines: 2)
    let value = UILabel.make(Theme.speedFont(size: 22))

    override init(style: CellStyle, reuseIdentifier: String?) {
        super.init(style: .default, reuseIdentifier: reuseIdentifier)
        value.setContentHuggingPriority(.required, for: .horizontal)
        value.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = UIStackView(.vertical, spacing: 3, [title, detail])
        let row = UIStackView(.horizontal, spacing: 14, alignment: .center, [tile, words, value])
        contentView.addSubview(row)
        row.pin(to: contentView, insets: UIEdgeInsets(top: 11, left: 14, bottom: 11, right: 6))
        accessoryType = .disclosureIndicator
        separatorInset.left = 88
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// Large numbers next to each other on one card.
final class StatsRow: UIView {
    init(_ stats: [(name: String, value: String)]) {
        super.init(frame: .zero)
        let columns = stats.map { stat -> UIView in
            let value = UILabel.make(Theme.speedFont(size: 28))
            value.text = stat.value
            value.adjustsFontSizeToFitWidth = true
            value.minimumScaleFactor = 0.5
            let name = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel)
            name.text = stat.name
            name.adjustsFontSizeToFitWidth = true
            name.minimumScaleFactor = 0.7
            let column = UIStackView(.vertical, spacing: 0, alignment: .center, [value, name])
            column.isAccessibilityElement = true
            column.accessibilityLabel = "\(stat.name): \(stat.value)"
            return column
        }
        let row = UIStackView(.horizontal, spacing: 10, columns)
        row.distribution = .fillEqually
        addSubview(row)
        row.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
