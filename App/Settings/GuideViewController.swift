import KudariCore
import UIKit

/// What every part of Kudari does, in short pages. It never opens by itself.
struct GuidePage {
    let title: String
    let blurb: String
    let icon: String
    let color: UIColor
    /// The bold start of each point, and the rest of it.
    let points: [(lead: String, text: String)]

    static var all: [GuidePage] { [
        GuidePage(title: "The map", blurb: "Look around, pick a look", icon: "map.fill", color: .systemGreen, points: [
            ("Look around", "by dragging the map. The arrow button brings it back to your car."),
            ("Zoom", "with a pinch, or turn the map with two fingers."),
            ("Tap a place", "such as a gas station or a cafe to get directions there. Settings picks which ones show."),
            ("Hold a finger on the map", "to drive there or to start a rally stage."),
            ("Change the look", "in Settings, under Map look. Rally turns the map into a 3D rally world."),
            ("No internet in the car?", "Save the map of an area on Wi-Fi first, in Settings, under Offline maps.")
        ]),
        GuidePage(title: "Recording a drive", blurb: "Start, stop, or let it start itself", icon: "largecircle.fill.circle", color: .systemRed, points: [
            ("Start drive", "records. You don't need a destination."),
            ("By itself:", "with Kudari open, a drive starts once you're clearly driving and ends after five minutes parked."),
            ("Screen off?", "It keeps recording."),
            ("Very short drives", "aren't saved: under 10 seconds, or about 160 feet.")
        ]),
        GuidePage(title: "Directions", blurb: "Search, routes and the voice", icon: "arrow.turn.up.right", color: .systemBlue, points: [
            ("Where to?", "finds a place by name or address. Tap the microphone to say it."),
            ("Search by kind", "with words like \"gas station\" to get the closest ones first."),
            ("Pick a route", "from the ones on the map before you start."),
            ("Miss a turn", "and Kudari finds a new way."),
            ("The speaker button", "switches between directions, only alerts, and silence."),
            ("Pick a voice", "in Settings, under Voice. Rally pace notes read corners like a co-driver.")
        ]),
        GuidePage(title: "Speed limits", blurb: "What the sign means", icon: "speedometer", color: Theme.accent, points: [
            ("EST.", "means nobody has mapped that limit, so it's a guess from the kind of road."),
            ("Wrong limit?", "Tap the sign and pick the right one. It's kept on your phone."),
            ("A warning", "when you go over the limit is off at first. Turn it on in Settings, under Driving."),
            ("Always trust the real sign.", "Map data can be old or wrong.")
        ]),
        GuidePage(title: "Rally stages", blurb: "Pace notes and timed runs", icon: "flag.fill", color: .systemOrange, points: [
            ("Make a stage:", "hold a finger on the map where it starts, then again where it ends."),
            ("The clock", "runs from line to line while you drive it, and shows if you're ahead of your best run."),
            ("Corners go by number:", "6 is a gentle bend and 1 is very tight. \"Square\" is a corner like at a junction, and a hairpin is the tightest."),
            ("Stay legal:", "a run that spends 10 seconds over the limit isn't timed, unless you change that in Settings."),
            ("Swap stages", "with friends as GPX files.")
        ]),
        GuidePage(title: "Trips", blurb: "Your drives, replays and pictures", icon: "list.bullet", color: .systemIndigo, points: [
            ("Open a drive", "to see it on the map, with its speed and a replay you can drag."),
            ("Share a picture", "of it, with the numbers and colors you pick."),
            ("Hold a drive", "in the list to share, rename or delete it.")
        ]),
        GuidePage(title: "The Garage", blurb: "Your cars, XP and ranks", icon: "car.fill", color: .systemTeal, points: [
            ("The car on top", "earns the XP and is your marker on the map. Swipe to switch cars."),
            ("Use your own car:", "pick a photo and Kudari cuts the car out and squishes it into a toy one. The photo stays on your phone."),
            ("XP", "is 10 for every mile, 50 for finishing a drive of at least half a mile, and 15 more for every mile of road you haven't driven before."),
            ("Speed", "never earns anything."),
            ("Ranks", "go up every 10 levels, from Wakaba to Kudari Legend at level 100.")
        ]),
        GuidePage(title: "The Road Book", blurb: "Collect every road you drive", icon: "book.fill", color: .systemBlue, points: [
            ("Every named road", "you drive gets a page, with its shape and how much of it you've done."),
            ("Straight, sweeper, twisty, touge:", "that's how twisty a road is. Touge is Japanese for a mountain pass, and those are the rare ones."),
            ("Offline drives", "are looked up later, once there is internet.")
        ]),
        GuidePage(title: "Friends", blurb: "Swap cards and make a crew", icon: "person.3.fill", color: .systemPurple, points: [
            ("Swap cards", "by scanning each other's code. It needs no internet and works with the Android app."),
            ("On Android,", "tap \"Phones won't link? Only send my card\" so its code fits an iPhone."),
            ("Rare cards", "come from high levels: foil starts at level 25 and holofoil at level 50."),
            ("A crew", "is your group of friends. They join by scanning its code, and you see the cars and levels of everyone you've swapped cards with."),
            ("Never shared:", "where you are, your drives and your routes.")
        ]),
        GuidePage(title: "Keep it safe", blurb: "Backups and your data", icon: "lock.fill", color: .systemGray, points: [
            ("Everything stays on this iPhone.", "Kudari has no account and no server."),
            ("Back up everything", "in Settings before you delete the app or change phones, and save the file somewhere else."),
            ("Import a backup", "to get it all back. Drives from the Android app come in the same way.")
        ])
    ] }
}

final class GuideViewController: ListViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "How Kudari works"
        navigationItem.largeTitleDisplayMode = .never
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { GuidePage.all.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let page = GuidePage.all[indexPath.row]
        let cell = RowCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = page.title
        cell.detailTextLabel?.text = page.blurb
        cell.imageView?.image = UIImage.tile(page.icon, page.color, size: 36)
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        navigationController?.pushViewController(GuidePageViewController(GuidePage.all[indexPath.row]), animated: true)
    }
}

final class GuidePageViewController: UIViewController {
    private let page: GuidePage

    init(_ page: GuidePage) {
        self.page = page
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground
        let picture = UIImageView(image: UIImage.tile(page.icon, page.color, size: 84))
        let heading = UILabel.make(Theme.bodyFont(size: 30, .bold), lines: 0)
        heading.text = page.title
        heading.accessibilityTraits = .header
        let blurb = UILabel.make(Theme.bodyFont(size: 17), .secondaryLabel, lines: 0)
        blurb.text = page.blurb
        [heading, blurb].forEach { $0.textAlignment = .center }
        let top = UIStackView(.vertical, spacing: 6, alignment: .center, [picture, heading, blurb])
        top.setCustomSpacing(14, after: picture)

        let points = UIStackView(.vertical, spacing: 16, page.points.map { point in
            let label = UILabel.make(Theme.bodyFont(size: 17), lines: 0)
            let text = NSMutableAttributedString(string: point.lead, attributes: [.font: Theme.bodyFont(size: 17, .semibold)])
            text.append(NSAttributedString(string: " " + point.text, attributes: [.font: Theme.bodyFont(size: 17), .foregroundColor: UIColor.secondaryLabel]))
            label.attributedText = text
            return label
        })
        let box = UIView()
        box.backgroundColor = Theme.card
        box.layer.cornerRadius = Theme.corner
        box.layer.cornerCurve = .continuous
        box.addSubview(points)
        points.pin(to: box, insets: UIEdgeInsets(top: 18, left: 18, bottom: 18, right: 18))

        let stack = UIStackView(.vertical, spacing: 24, [top, box])
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.pin(to: scroll, insets: UIEdgeInsets(top: 20, left: 20, bottom: 30, right: 20))
        stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -40).isActive = true
    }
}
