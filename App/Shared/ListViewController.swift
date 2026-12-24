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
    private var picked: Int?
    private let pick: (Int) -> Void

    init(_ title: String, _ options: [String], picked: Int?, pick: @escaping (Int) -> Void) {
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
