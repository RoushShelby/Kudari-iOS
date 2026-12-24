import KudariCore
import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private let tabs = UITabBarController()
    private let trips = TripsViewController(style: .insetGrouped)
    private let garage = GarageViewController(style: .insetGrouped)
    private let stages = StagesViewController(style: .insetGrouped)

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        #if DEBUG
        if let screen = ProcessInfo.processInfo.environment["KUDARI_SCREEN"] { Preferences.isSetUp = screen != "setup" }
        #endif
        _ = TripStore.shared
        _ = RoadBookStore.shared
        let drive = DriveMapViewController()
        drive.tabBarItem = UITabBarItem(title: "Drive", image: UIImage(systemName: "location.north.fill"), tag: 0)
        tabs.viewControllers = [
            drive,
            tab(trips, "Trips", "list.bullet"),
            tab(garage, "Garage", "car.fill"),
            tab(stages, "Stages", "flag.fill"),
            tab(SettingsViewController(style: .insetGrouped), "Settings", "gear")
        ]
        if #available(iOS 15, *) {
            // Newer versions make the bar clear over the map, where its names can't be read.
            let bar = UITabBarAppearance()
            bar.configureWithDefaultBackground()
            tabs.tabBar.scrollEdgeAppearance = bar
        }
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

    private func tab(_ root: UIViewController, _ title: String, _ icon: String) -> UIViewController {
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.prefersLargeTitles = true
        navigation.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon), selectedImage: nil)
        return navigation
    }

    /// A backup or a GPX file sent to Kudari from Files, Mail or AirDrop.
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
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
