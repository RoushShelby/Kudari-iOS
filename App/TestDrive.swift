#if DEBUG
import KudariCore
import MapLibre
import UIKit

/// Opens a screen for the screenshots that GitHub takes of every build. Not in the install file.
/// The simulator plays a made-up drive through downtown Austin.
enum TestDrive {
    private static let end = Place(name: "Test finish", lat: 30.2900, lng: -97.7350)

    static func run(_ tabs: UITabBarController, trips: TripsViewController, garage: GarageViewController, stages: StagesViewController) {
        guard let screen = ProcessInfo.processInfo.environment["KUDARI_SCREEN"] else { return }
        let session = DriveSession.shared
        func later(_ seconds: Double, _ work: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        }
        switch screen {
        case "plan":
            session.go(to: end)
        case "drive":
            session.go(to: end)
            later(8) { session.startDrive() }
            later(75) { session.stopDrive() }
        case "stage":
            Preferences.mapLook = .rally
            // "lat,lng;lat,lng" of the start and the finish, on the simulated drive.
            let spots = (ProcessInfo.processInfo.environment["KUDARI_STAGE"] ?? "").split(separator: ";").map { pair -> Stage.Spot in
                let numbers = pair.split(separator: ",").compactMap { Double($0) }
                return Stage.Spot(lat: numbers[0], lng: numbers[1])
            }
            guard spots.count == 2 else { return }
            var stage = StageStore.shared.stage("test-stage") ?? Stage(name: "Test stage", start: spots[0], finish: spots[1])
            stage.id = "test-stage"
            StageStore.shared.save(stage)
            // The test car goes 45 where 30 is allowed, and the run has to count to be replayed.
            Preferences.timeStagesOverLimit = true
            session.go(to: stage)
            later(6) { session.startDrive() }
        case "trip":
            tabs.selectedIndex = 1
            later(3) { if let newest = TripStore.shared.summaries.first { trips.open(newest) } }
        case "garage":
            tabs.selectedIndex = 2
            // A first car that gets the test drive, then a second one.
            if GarageStore.shared.cars.isEmpty {
                let car = GarageCar(name: "Test hatch", presetKey: "hatch-blue", backgroundKey: "rally", createdAtMs: Clock.nowMs)
                GarageStore.shared.add(GarageCar(name: "Test coupe", presetKey: "coupe-yellow", createdAtMs: Clock.nowMs))
                GarageStore.shared.add(car)
                later(2) { TripStore.shared.adopt(car.id) }
            }
        case "swap", "binder", "card", "my-card", "card-back", "customize":
            tabs.selectedIndex = 2
            func friend(_ name: String, _ preset: String, _ driver: String, miles: Double) -> String {
                let drive = GarageDrive(id: name, vehicleId: "x", finishedAtMs: 0, distanceMeters: miles * 1609.344, trace: RoadTrace())
                let car = GarageCar(id: preset, name: name, presetKey: preset, backgroundKey: "rally", createdAtMs: 0)
                let progress = GarageXp.progressByCar([drive])["x"] ?? GarageProgress()
                return FriendCardCode.encode(FriendCard(car, progress, driver: driver, style: CardStyle(), photo: nil))
            }
            if FriendBinder.shared.cards.isEmpty {
                FriendBinder.shared.add(friend("Test sedan", "sedan-red", "", miles: 300), pictures: [:])
                FriendBinder.shared.add(friend("Test coupe", "coupe-blue", "Second tester", miles: 3_000), pictures: [:])
                FriendBinder.shared.add(friend("Test rally car", "hatch-yellow", "Tester", miles: 8_000), pictures: [:])
            }
            later(2) {
                switch screen {
                case "swap": garage.navigationController?.pushViewController(SwapViewController(), animated: false)
                case "binder": garage.navigationController?.pushViewController(BinderViewController(), animated: false)
                case "my-card": garage.navigationController?.pushViewController(CardLookViewController(), animated: false)
                case "card-back":
                    let card = CardLookViewController()
                    garage.navigationController?.pushViewController(card, animated: false)
                    later(1) { card.flip() }
                case "customize": garage.present(UINavigationController(rootViewController: CustomizeGarageViewController()), animated: false)
                default:
                    guard let entry = FriendBinder.shared.cards.first, let card = entry.card else { return }
                    garage.navigationController?.pushViewController(CardViewController(card, entry), animated: false)
                }
            }
        case "groups", "group", "group-code":
            tabs.selectedIndex = 2
            if GarageStore.shared.cars.isEmpty { GarageStore.shared.add(GarageCar(name: "Test hatch", presetKey: "hatch-blue", createdAtMs: Clock.nowMs)) }
            if GroupStore.shared.groups.isEmpty {
                func friend(_ name: String, _ preset: String, _ driver: String, miles: Double) -> DriverGroup.Member {
                    let drive = GarageDrive(id: name, vehicleId: "x", finishedAtMs: 0, distanceMeters: miles * 1609.344, trace: RoadTrace())
                    let car = GarageCar(id: preset, name: name, presetKey: preset, createdAtMs: 0)
                    let progress = GarageXp.progressByCar([drive])["x"] ?? GarageProgress()
                    return .init(card: FriendCard(car, progress, driver: driver, style: CardStyle(), photo: nil), updatedAtMs: 1)
                }
                if let group = GroupStore.shared.create("Test group") {
                    GroupStore.shared.take(DriverGroup.Shared(id: group.id, name: group.name, colorRgb: group.colorRgb, members: [
                        friend("Test sedan", "sedan-red", "First tester", miles: 300), friend("Test coupe", "coupe-yellow", "Second tester", miles: 3_000),
                        friend("Test rally car", "hatch-yellow", "Third tester", miles: 8_000)
                    ]))
                }
            }
            later(2) {
                guard let group = GroupStore.shared.groups.first else { return }
                let page: UIViewController = screen == "groups" ? GroupsViewController()
                    : screen == "group" ? GroupViewController(group.id) : GroupCodeViewController(group.id)
                garage.navigationController?.pushViewController(page, animated: false)
            }
        case "roads":
            tabs.selectedIndex = 2
            later(1) { garage.navigationController?.pushViewController(RoadBookViewController(), animated: false) }
        case "complete":
            tabs.selectedIndex = 1
            later(3) {
                TripStore.shared.load(TripStore.shared.summaries.first?.id ?? "") { trip in
                    guard let trip = trip else { return }
                    tabs.present(UINavigationController(rootViewController: DriveCompleteViewController(trip)), animated: false)
                }
            }
        case "road":
            tabs.selectedIndex = 2
            later(4) {
                guard let road = RoadBookStore.shared.book.roads.first else { return }
                garage.navigationController?.pushViewController(RoadViewController(road), animated: false)
            }
        case "offline":
            tabs.selectedIndex = 4
            let area = MLNCoordinateBounds(
                sw: CLLocationCoordinate2D(latitude: 30.25, longitude: -97.77),
                ne: CLLocationCoordinate2D(latitude: 30.30, longitude: -97.72)
            )
            let open = { (tabs.selectedViewController as? UINavigationController)?.pushViewController($0, animated: false) }
            later(1) { open(OfflineMapsViewController()) }
            later(2) { OfflineMaps.shared.save("Downtown Austin", area) { NSLog("Kudari saves a map area: %d", $0 ? 1 : 0) } }
        case "pick-area":
            tabs.selectedIndex = 4
            later(3) { (tabs.selectedViewController as? UINavigationController)?.pushViewController(PickAreaViewController(), animated: false) }
        case "share", "share-rally":
            tabs.selectedIndex = 1
            Preferences.shareLook = screen == "share" ? ShareLook() : ShareLook(layout: .rally, background: .rally, tint: .gold, isDark: true, showsCar: true, showsDate: true)
            later(3) {
                TripStore.shared.load(TripStore.shared.summaries.first?.id ?? "") { trip in
                    guard let trip = trip else { return }
                    tabs.present(UINavigationController(rootViewController: ShareCardViewController(varied(trip))), animated: false)
                }
            }
        case "add-car":
            tabs.selectedIndex = 2
            later(2) { garage.present(UINavigationController(rootViewController: AddCarViewController()), animated: false) }
        case "squish", "squish-done", "squish-edit", "squish-wheels":
            // The photo is put into the simulator by the test, and isn't part of the app.
            let photo = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("test-car.jpg")
            guard let picture = UIImage(contentsOfFile: photo.path) else { return NSLog("Kudari has no test photo") }
            tabs.selectedIndex = 2
            later(2) {
                let add = AddCarViewController()
                let pages = UINavigationController(rootViewController: add)
                garage.present(pages, animated: false)
                later(1) { add.squish(picture) }
                guard screen != "squish" else { return }
                later(16) {
                    guard let squish = pages.topViewController as? SquishViewController else { return }
                    switch screen {
                    case "squish-edit": squish.fixCutOut()
                    case "squish-wheels": squish.fixWheels()
                    default:
                        squish.finish()
                        later(1) { add.save() }
                    }
                }
            }
        case "graph":
            tabs.selectedIndex = 1
            later(2) {
                TripStore.shared.load(TripStore.shared.summaries.first?.id ?? "") { trip in
                    guard let trip = trip else { return }
                    let detail = TripDetailViewController(varied(trip))
                    trips.navigationController?.pushViewController(detail, animated: false)
                    later(1) {
                        guard let scroll = detail.view.subviews.first(where: { $0 is UIScrollView }) as? UIScrollView else { return }
                        scroll.contentOffset.y = scroll.contentSize.height - scroll.bounds.height
                    }
                }
            }
        case "link":
            _ = tabs.view.window.flatMap { _ in UIApplication.shared.delegate?.application?(.shared, open: URL(string: "geo:0,0?q=30.2850,-97.7365(Test%20cafe)")!, options: [:]) }
        case "search":
            let search = SearchViewController(near: .init(lat: 30.2672, lng: -97.7431)) { _ in }
            later(2) { tabs.present(UINavigationController(rootViewController: search), animated: false) }
            later(4) { search.type("coffee") }
        case "stage-replay":
            guard var stage = StageStore.shared.stage("test-stage"), stage.bestTrace.count >= 2 else { return }
            // A second, slower run.
            stage.runs = 2
            stage.lastTrace = stage.bestTrace.map { TracePoint(lat: $0.lat, lng: $0.lng, tMs: $0.tMs * 11 / 10) }
            stage.lastMs = stage.bestMs.map { $0 * 11 / 10 }
            tabs.selectedIndex = 3
            stages.navigationController?.pushViewController(StageDetailViewController(stage), animated: false)
        case "wide":
            Preferences.mapLook = .modern
            if #available(iOS 16, *) {
                later(2) {
                    tabs.view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { NSLog("Kudari: %@", "\($0)") }
                }
            }
            session.go(to: end)
            later(5) { session.startDrive() }
        case "trips": tabs.selectedIndex = 1
        case "stages": tabs.selectedIndex = 3
        case "settings": tabs.selectedIndex = 4
        case "guide", "guide-page", "voices":
            tabs.selectedIndex = 4
            let page: UIViewController = screen == "guide" ? GuideViewController()
                : screen == "voices" ? VoicePickerViewController() : GuidePageViewController(GuidePage.all[4])
            later(1) { (tabs.selectedViewController as? UINavigationController)?.pushViewController(page, animated: false) }
        case "choice":
            tabs.selectedIndex = 4
            later(1) {
                let list = ChoiceViewController("Map look", MapLook.allCases.map { $0.label }, picked: 1) { _ in }
                (tabs.selectedViewController as? UINavigationController)?.pushViewController(list, animated: false)
            }
        case "solid":
            GlassStyle.look = GlassLook(.off)
            later(20) { GlassStyle.look = GlassLook() }
            session.go(to: end)
        case "glass-page", "glass-tinted", "glass-clear", "glass-frosted":
            if screen == "glass-tinted" { GlassStyle.look = GlassLook(.tinted) }
            if screen == "glass-clear" { GlassStyle.look = GlassLook(.clear) }
            if screen == "glass-frosted" { GlassStyle.look = GlassLook(.frosted) }
            if screen == "glass-clear" || screen == "glass-frosted" {
                session.go(to: end)
            } else {
                tabs.selectedIndex = 4
                later(3) { (tabs.selectedViewController as? UINavigationController)?.pushViewController(GlassViewController(), animated: false) }
            }
            later(16) { GlassStyle.look = GlassLook() }
        case "lens":
            Preferences.mapLook = .rally
            session.go(to: end)
            later(4) { (tabs as? FloatingTabController)?.holdLens() }
        case "satellite": Preferences.mapLook = .satellite
        case "minimal":
            Preferences.mapLook = .minimal
            Preferences.tiltedMap = false
        default: break
        }
        if screen == "trip" {
            // Shows the share picture's file size in the log: proof that it was drawn.
            later(4) {
                TripStore.shared.load(TripStore.shared.summaries.first?.id ?? "") { trip in
                    guard let trip = trip, let png = ShareCard(trip: trip, look: ShareLook(), car: nil).image().pngData() else { return }
                    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    try? png.write(to: folder.appendingPathComponent("share.png"))
                    try? Data(GpxCodec.gpx(for: trip).utf8).write(to: folder.appendingPathComponent("trip.gpx"))
                }
            }
        }
    }

    /// The test car never changes speed, so this makes up ups and downs to look at.
    private static func varied(_ trip: Trip) -> Trip {
        var trip = trip
        func speed(_ share: Double) -> Double { max(0, 26 + 16 * sin(share * 14) + 6 * sin(share * 41)) }
        for i in trip.speedSamples.indices {
            trip.speedSamples[i].speed = speed(Double(i) / Double(trip.speedSamples.count))
            trip.speedSamples[i].limitKnown = i > 6
        }
        for i in trip.routePoints.indices { trip.routePoints[i].speed = speed(Double(i) / Double(trip.routePoints.count)) }
        let speeds = trip.speedSamples.map { $0.speed }
        trip.maxSpeedMph = speeds.max() ?? 0
        trip.avgSpeedMph = speeds.reduce(0, +) / Double(max(1, speeds.count))
        trip.distanceMeters = trip.avgSpeedMph / SpeedUnit.mphPerMeterPerSecond * Double(trip.durationSeconds)
        return trip
    }
}
#endif
