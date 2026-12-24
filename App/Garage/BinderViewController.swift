import KudariCore
import UIKit

/// Every friend's card, two in a row.
final class BinderViewController: UICollectionViewController, UICollectionViewDelegateFlowLayout {
    private var cards: [(entry: BinderCard, card: FriendCard)] = []
    private let order = UISegmentedControl(items: ["Newest", "Rarest"])
    private let empty = EmptyView("rectangle.stack.fill", "No Cards Yet", "Meet another Kudari driver? Swap cards from the Garage and theirs stays here, on your phone.")

    init() {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 12
        layout.minimumLineSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        super.init(collectionViewLayout: layout)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        title = "Binder"
        order.selectedSegmentIndex = 0
        order.addTarget(self, action: #selector(reload), for: .valueChanged)
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: order)
        collectionView.backgroundColor = .systemGroupedBackground
        collectionView.register(Cell.self, forCellWithReuseIdentifier: "card")
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: FriendBinder.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        cards = FriendBinder.shared.cards.compactMap { entry in entry.card.map { (entry, $0) } }
        if order.selectedSegmentIndex == 1 { cards.sort { $0.card.xp > $1.card.xp } }
        collectionView.backgroundView = cards.isEmpty ? empty : nil
        collectionView.reloadData()
    }

    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { cards.count }

    override func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
        (cell as? Cell)?.card.show(cards[indexPath.item].card)
        return cell
    }

    func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = ((view.bounds.width - view.adjustedContentInset.left - view.adjustedContentInset.right - 44) / 2).rounded(.down)
        // The picture, and four lines of text.
        return CGSize(width: width, height: ((width - 20) * 9 / 16 + 96).rounded(.up))
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let (entry, card) = cards[indexPath.item]
        navigationController?.pushViewController(CardViewController(card, entry), animated: true)
    }

    private final class Cell: UICollectionViewCell {
        let card = FriendCardView(small: true)

        override init(frame: CGRect) {
            super.init(frame: frame)
            contentView.addSubview(card)
            card.pin(to: contentView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    }
}

/// One friend's card, large.
final class CardViewController: UIViewController {
    /// Nil for a card that is only known from a group.
    private let entry: BinderCard?
    private let card: FriendCard

    init(_ card: FriendCard, _ entry: BinderCard?) {
        self.entry = entry
        self.card = card
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = card.driver.isEmpty ? "Friend's card" : card.driver
        navigationItem.largeTitleDisplayMode = .never
        if entry != nil { navigationItem.rightBarButtonItem = .round("trash", "Remove this card", self, #selector(remove)) }
        view.backgroundColor = .systemGroupedBackground
        let picture = FriendCardView()
        picture.show(card)
        let days = DateFormatter()
        days.dateStyle = .medium
        func day(_ ms: Int64) -> String { days.string(from: Date(timeIntervalSince1970: Double(ms) / 1000)) }
        let note = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
        note.textAlignment = .center
        note.text = entry.map {
            "First swapped \(day($0.metAtMs)). Card from \(day($0.updatedAtMs)).\nSwap again to see how far the car has come."
        } ?? "This card comes from your group. Swap cards with this driver to keep it in your binder, with their own picture."
        var parts: [UIView] = [picture, note]
        if let social = card.social {
            // Shown and copied, never opened: it came from someone else's phone.
            parts.insert(ActionButton(social.text, icon: "doc.on.doc", color: .tertiarySystemFill, textColor: .label) {
                UIPasteboard.general.string = social.handle
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }, at: 1)
        }
        let stack = UIStackView(.vertical, spacing: 16, parts)
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.pin(to: scroll, insets: UIEdgeInsets(top: 20, left: 20, bottom: 24, right: 20))
        stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -40).isActive = true
    }

    @objc private func remove() {
        confirm("Remove this card?", "You can get it back by scanning your friend's code again.", button: "Remove") { [weak self] in
            guard let self = self else { return }
            FriendBinder.shared.remove(self.card)
            self.navigationController?.popViewController(animated: true)
        }
    }
}
