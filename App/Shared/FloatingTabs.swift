import UIKit

/// The app's five sections under a tab bar that floats over them. The bar shrinks to its symbols
/// while a list is scrolled down and while driving, and grows back when scrolling up.
final class FloatingTabController: UITabBarController, UINavigationControllerDelegate {
    private let bar = FloatingTabBar()
    private var barHeight: NSLayoutConstraint?
    private var isSmall = false
    private weak var watched: UIScrollView?

    override func viewDidLoad() {
        super.viewDidLoad()
        tabBar.isHidden = true
        bar.onPick = { [weak self] in self?.pick($0) }
        NotificationCenter.default.addObserver(self, selector: #selector(matchMap), name: Preferences.changed, object: nil)
        view.addSubview(bar)
        bar.translatesAutoresizingMaskIntoConstraints = false
        let height = bar.heightAnchor.constraint(equalToConstant: FloatingTabBar.height)
        barHeight = height
        let wide = bar.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -24)
        wide.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height, wide, bar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            bar.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            bar.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(sessionChanged), name: DriveSession.changed, object: nil)
    }

    override var viewControllers: [UIViewController]? {
        didSet {
            bar.show((viewControllers ?? []).map { $0.tabBarItem })
            for case let navigation as UINavigationController in viewControllers ?? [] { navigation.delegate = self }
            refresh()
        }
    }

    override var selectedIndex: Int { didSet { refresh() } }
    override var selectedViewController: UIViewController? { didSet { refresh() } }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if view.subviews.last !== bar { view.bringSubviewToFront(bar) }
        makeRoom()
    }

    /// Everything that must stay reachable ends above the bar.
    private func makeRoom() {
        for child in viewControllers ?? [] {
            // Lists keep the same room for a small bar, so that they don't jump.
            let height = child is UINavigationController || !isSmall ? FloatingTabBar.height : FloatingTabBar.smallHeight
            let room = height + 10 - (view.safeAreaInsets.bottom)
            if abs(child.additionalSafeAreaInsets.bottom - room) > 0.5 { child.additionalSafeAreaInsets.bottom = room }
        }
    }

    private func pick(_ index: Int) {
        guard index != selectedIndex else {
            // Tapping the open section goes back to its start, like in every iPhone app.
            if let navigation = selectedViewController as? UINavigationController {
                if navigation.viewControllers.count > 1 {
                    navigation.popToRootViewController(animated: true)
                } else if let list = navigation.topViewController?.view as? UIScrollView {
                    list.setContentOffset(CGPoint(x: 0, y: -list.adjustedContentInset.top), animated: true)
                }
            }
            shrink(false)
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        selectedIndex = index
    }

    private func refresh() {
        guard isViewLoaded else { return }
        bar.select(selectedIndex)
        matchMap()
        watch()
        shrink(isDrivingShown)
    }

    /// Dark over the dark aerial pictures, like the glass on the drive screen.
    @objc private func matchMap() {
        bar.overrideUserInterfaceStyle = selectedIndex == 0 && Preferences.mapLook == .satellite ? .dark : .unspecified
    }

    private var isDrivingShown: Bool { selectedIndex == 0 && DriveSession.shared.isDriving }

    @objc private func sessionChanged() { if selectedIndex == 0 { shrink(isDrivingShown) } }

    private func shrink(_ small: Bool) {
        guard small != isSmall else { return }
        isSmall = small
        barHeight?.constant = small ? FloatingTabBar.smallHeight : FloatingTabBar.height
        Motion.spring {
            self.bar.setSmall(small)
            self.makeRoom()
            self.view.layoutIfNeeded()
        }
    }

    #if DEBUG
    /// For a picture of the lens between two sections.
    func holdLens() { bar.holdLens(at: bar.bounds.width * 0.34) }
    #endif

    // MARK: Scrolling

    func navigationController(_ navigation: UINavigationController, didShow shown: UIViewController, animated: Bool) {
        watch()
        shrink(false)
    }

    /// Listens to the finger that scrolls the page being shown, without getting in its way.
    private func watch() {
        watched?.panGestureRecognizer.removeTarget(self, action: #selector(scrolled))
        let page = (selectedViewController as? UINavigationController)?.topViewController
        let list = page.flatMap { $0.isViewLoaded ? $0.view : nil }
        watched = list as? UIScrollView ?? list?.subviews.first { $0 is UIScrollView } as? UIScrollView
        watched?.panGestureRecognizer.addTarget(self, action: #selector(scrolled))
    }

    @objc private func scrolled(_ pan: UIPanGestureRecognizer) {
        guard let list = watched, pan.state == .changed else { return }
        let moved = pan.translation(in: list).y
        // A page that fits the screen has nothing to make room for.
        let scrolls = list.contentSize.height > list.bounds.height
        if moved < -30, scrolls { shrink(true) } else if moved > 30 { shrink(false) }
    }
}

/// A capsule of glass with the sections, and a pill that slides to the one that is open.
private final class FloatingTabBar: UIView, UILargeContentViewerInteractionDelegate {
    static let height: CGFloat = 60
    static let smallHeight: CGFloat = 46

    var onPick: ((Int) -> Void)?
    private let pill = UIView()
    private let lens = GlassView(.lens)
    private let tick = UISelectionFeedbackGenerator()
    private var hovered = 0
    private let row = UIStackView(.horizontal, spacing: 0, [])
    private var tabs: [TabButton] = []
    private var selected = 0
    private var isSmall = false

    init() {
        super.init(frame: .zero)
        GlassView.add(behind: self)
        pill.backgroundColor = .tertiarySystemFill
        pill.isUserInteractionEnabled = false
        pill.layer.cornerCurve = .continuous
        addSubview(pill)
        row.distribution = .fillEqually
        addSubview(row)
        row.pin(to: self, insets: UIEdgeInsets(top: 4, left: 5, bottom: 4, right: 5))
        accessibilityTraits = .tabBar
        NotificationCenter.default.addObserver(self, selector: #selector(roundAgain), name: GlassStyle.changed, object: nil)
        addInteraction(UILargeContentViewerInteraction(delegate: self))
        lens.isHidden = true
        addSubview(lens)
        let slide = UIPanGestureRecognizer(target: self, action: #selector(slid))
        slide.maximumNumberOfTouches = 1
        addGestureRecognizer(slide)
    }

    // MARK: Sliding

    /// A clear lens follows a finger along the bar, and opens the section it is let go over.
    @objc private func slid(_ pan: UIPanGestureRecognizer) {
        let x = pan.location(in: self).x
        switch pan.state {
        case .began:
            holdLens(at: x)
        case .changed:
            let half = tabWidth / 2
            // It gets longer and flatter the faster it goes.
            let speed = min(1, abs(pan.velocity(in: self).x) / 1200)
            lens.transform = UIAccessibility.isReduceMotionEnabled ? .identity : CGAffineTransform(scaleX: 1.12 + speed * 0.22, y: 1.14 - speed * 0.1)
            lens.center.x = min(bounds.width - 5 - half, max(5 + half, x))
            let now = index(at: x)
            if now != hovered {
                hovered = now
                tick.selectionChanged()
            }
        case .ended:
            dropLens(on: index(at: x))
        default:
            dropLens(on: selected)
        }
    }

    func holdLens(at x: CGFloat) {
        lens.frame = pill.frame
        lens.isHidden = false
        lens.alpha = 0
        hovered = selected
        Motion.spring(0.35, bounce: 0.6) {
            self.lens.alpha = 1
            self.pill.alpha = 0
            self.lens.transform = UIAccessibility.isReduceMotionEnabled ? .identity : CGAffineTransform(scaleX: 1.12, y: 1.14)
            self.lens.center.x = min(self.bounds.width - 5 - self.tabWidth / 2, max(5 + self.tabWidth / 2, x))
        }
    }

    private func dropLens(on index: Int) {
        if index != selected { onPick?(index) }
        Motion.spring(0.45, bounce: 0.6, {
            self.lens.transform = .identity
            self.lens.center = self.pill.center
            self.lens.alpha = 0
            self.pill.alpha = 1
        }, then: { if self.pill.alpha == 1 { self.lens.isHidden = true } })
    }

    private var tabWidth: CGFloat { (bounds.width - 10) / CGFloat(max(1, tabs.count)) }

    private func index(at x: CGFloat) -> Int { min(tabs.count - 1, max(0, Int((x - 5) / tabWidth))) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ items: [UITabBarItem]) {
        tabs.forEach { $0.removeFromSuperview() }
        tabs = items.enumerated().map { i, item in TabButton(item) { [weak self] in self?.onPick?(i) } }
        tabs.forEach(row.addArrangedSubview)
        select(selected)
    }

    func select(_ index: Int) {
        let isNew = index != selected
        selected = index
        for (i, tab) in tabs.enumerated() { tab.isOpen = i == index }
        if isNew { Motion.spring { self.placePill() } } else { placePill() }
    }

    @objc private func roundAgain() { setNeedsLayout() }

    func setSmall(_ small: Bool) {
        isSmall = small
        tabs.forEach { $0.showsName = !small }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placePill()
    }

    private func placePill() {
        guard tabs.indices.contains(selected), bounds.width > 0 else { return }
        let width = tabWidth
        pill.frame = CGRect(x: 5 + width * CGFloat(selected), y: 4, width: width, height: bounds.height - 8)
        pill.layer.cornerRadius = GlassStyle.capsuleRadius(pill.frame.size)
    }

    private final class TabButton: UIControl {
        private let onTap: () -> Void
        private let icon = UIImageView()
        private let name = UILabel.make(.systemFont(ofSize: 10, weight: .semibold))

        init(_ item: UITabBarItem, onTap: @escaping () -> Void) {
            self.onTap = onTap
            super.init(frame: .zero)
            icon.image = item.image?.withConfiguration(UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold))
            icon.contentMode = .center
            name.text = item.title
            name.textAlignment = .center
            let stack = UIStackView(.vertical, spacing: 2, alignment: .center, [icon, name])
            stack.isUserInteractionEnabled = false
            addSubview(stack)
            stack.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor),
                icon.heightAnchor.constraint(equalToConstant: 26)
            ])
            isAccessibilityElement = true
            accessibilityLabel = item.title
            showsLargeContentViewer = true
            largeContentTitle = item.title
            largeContentImage = item.image
            addTarget(self, action: #selector(tapped), for: .touchUpInside)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        var isOpen = false {
            didSet {
                icon.tintColor = isOpen ? Theme.accent : .label
                name.textColor = isOpen ? Theme.accent : .label
                accessibilityTraits = isOpen ? [.button, .selected] : .button
            }
        }

        var showsName = true {
            didSet {
                guard name.isHidden == showsName else { return }
                name.isHidden = !showsName
                name.alpha = showsName ? 1 : 0
            }
        }

        override var isHighlighted: Bool { didSet { Motion.press(icon, isHighlighted) } }

        @objc private func tapped() { onTap() }
    }
}
