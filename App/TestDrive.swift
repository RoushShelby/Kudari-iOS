#if DEBUG
import KudariCore
import UIKit

/// Opens a screen for the screenshots that GitHub takes of every build. Not in the install file.
/// The simulator plays a made-up drive through downtown Austin.
enum TestDrive {
    private static let end = Place(name: "Test finish", lat: 30.2900, lng: -97.7350)

    static func run(_ tabs: UITabBarController, trips: TripsViewController) {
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
            session.go(to: stage)
            later(6) { session.startDrive() }
        case "trip":
            tabs.selectedIndex = 1
            later(3) { if let newest = TripStore.shared.summaries.first { trips.open(newest) } }
        case "trips": tabs.selectedIndex = 1
        case "stages": tabs.selectedIndex = 2
        case "settings": tabs.selectedIndex = 3
        case "satellite": Preferences.mapLook = .satellite
        case "modern": Preferences.mapLook = .modern
        default: break
        }
        if screen == "trip" {
            // Shows the share picture's file size in the log: proof that it was drawn.
            later(4) {
                TripStore.shared.load(TripStore.shared.summaries.first?.id ?? "") { trip in
                    guard let trip = trip, let png = ShareCard.image(for: trip).pngData() else { return }
                    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    try? png.write(to: folder.appendingPathComponent("share.png"))
                    try? Data(GpxCodec.gpx(for: trip).utf8).write(to: folder.appendingPathComponent("trip.gpx"))
                }
            }
        }
    }
}
#endif
