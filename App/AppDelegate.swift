import KudariCore
import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var tabs = FloatingTabController()
    private var drive = DriveMapViewController()
    private var trips = TripsViewController()
    private var garage = GarageViewController()
    private var stages = StagesViewController()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        #if DEBUG
        if let screen = ProcessInfo.processInfo.environment["KUDARI_SCREEN"] { Preferences.isSetUp = screen != "setup" }
        #endif
        _ = TripStore.shared
        _ = RoadBookStore.shared
        fillTabs()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.tintColor = Theme.accent
        window.rootViewController = tabs
        window.overrideUserInterfaceStyle = Preferences.appearance.style
        NotificationCenter.default.addObserver(forName: Preferences.changed, object: nil, queue: .main) { [weak window] _ in
            window?.overrideUserInterfaceStyle = Preferences.appearance.style
        }
        window.makeKeyAndVisible()
        self.window = window
        if !Preferences.isSetUp {
            tabs.present(SetupViewController { DriveSession.shared.opened() }, animated: false)
        }
        #if DEBUG
        TestDrive.run(tabs, trips: trips, garage: garage, stages: stages)
        #endif
        return true
    }

    private func fillTabs() {
        drive.tabBarItem = UITabBarItem(title: "Drive", image: UIImage(systemName: "location.north.fill"), tag: 0)
        tabs.viewControllers = [
            drive,
            tab(trips, "Trips", "list.bullet"),
            tab(garage, "Garage", "car.fill"),
            tab(stages, "Stages", "flag.fill"),
            tab(SettingsViewController(), "Settings", "gear")
        ]
    }

    /// Makes every screen again in the color that was just picked. Drives, routes and lists live
    /// outside the screens, so nothing is lost.
    func recolor(showingPicker: Bool = true) {
        guard let window = window else { return }
        let open = tabs.selectedIndex
        Theme.takeAccent()
        tabs = FloatingTabController()
        drive = DriveMapViewController()
        trips = TripsViewController()
        garage = GarageViewController()
        stages = StagesViewController()
        fillTabs()
        tabs.selectedIndex = showingPicker ? 4 : open
        if showingPicker { (tabs.selectedViewController as? UINavigationController)?.pushViewController(SettingsViewController.colorPicker(), animated: false) }
        UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve, animations: {
            window.tintColor = Theme.accent
            window.rootViewController = self.tabs
        })
    }

    private func tab(_ root: UIViewController, _ title: String, _ icon: String) -> UIViewController {
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.prefersLargeTitles = true
        // Blurred without a line under it, as bars look now.
        let bar = UINavigationBarAppearance()
        bar.configureWithDefaultBackground()
        bar.shadowColor = .clear
        navigation.navigationBar.standardAppearance = bar
        navigation.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon), selectedImage: nil)
        return navigation
    }

    /// A `geo:` link tapped in another app.
    private func open(_ link: MapLink, _ text: String) {
        tabs.presentedViewController?.dismiss(animated: false)
        tabs.selectedIndex = 0
        if case .spot(let lat, let lng, let name) = link {
            DriveSession.shared.go(to: Place(link: name, lat: lat, lng: lng))
        } else {
            drive.openSearch(for: text)
        }
    }

    /// A backup or a GPX file sent to Kudari from Files, Mail or AirDrop.
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
        if !url.isFileURL {
            guard Preferences.isSetUp, let link = MapLink.parse(url.absoluteString) else { return false }
            open(link, url.absoluteString)
            return true
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return false }
        // iOS leaves its own copy of a file that was sent here.
        if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
        tabs.presentedViewController?.dismiss(animated: false)
        if url.pathExtension.lowercased() == "gpx" {
            tabs.selectedIndex = 3
            stages.loadViewIfNeeded()
            stages.importGpx(data, name: url.deletingPathExtension().lastPathComponent)
        } else {
            tabs.selectedIndex = 1
            trips.navigationController?.popToRootViewController(animated: false)
            trips.importBackup(data)
        }
        return true
    }
}
