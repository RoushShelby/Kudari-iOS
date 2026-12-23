import Foundation
import KudariCore

/// Finds driving routes: OSRM, tried twice, then Valhalla. With tolls avoided, Valhalla goes first.
final class RouteService {
    struct Answer {
        let routes: [Route]
        /// Tolls were to be avoided, but every way there has one.
        let tollsUnavoidable: Bool
    }

    private var generation = 0

    /// Only the newest request answers; `done` gets nil when no server could help.
    func find(_ stops: [Stage.Spot], avoidTolls: Bool, then done: @escaping (Answer?) -> Void) {
        generation += 1
        let mine = generation
        let osrm = URLRequest(url: Routing.osrmURL(stops))
        var valhalla = URLRequest(url: Routing.valhallaURL)
        valhalla.httpMethod = "POST"
        valhalla.setValue("application/json", forHTTPHeaderField: "Content-Type")
        valhalla.httpBody = Routing.valhallaBody(stops, avoidTolls: avoidTolls)

        let order = avoidTolls ? [valhalla, osrm] : [osrm, osrm, valhalla]
        ask(order, avoidTolls: avoidTolls, fallback: nil) { answer in
            DispatchQueue.main.async {
                if mine == self.generation { done(answer) }
            }
        }
    }

    func cancel() { generation += 1 }

    private func ask(_ servers: [URLRequest], avoidTolls: Bool, fallback: [Route]?, then done: @escaping (Answer?) -> Void) {
        guard let next = servers.first else {
            done(fallback.map { Answer(routes: $0, tollsUnavoidable: avoidTolls) })
            return
        }
        Net.fetch(next) { data in
            let routes = data.flatMap(Routing.parse)
            let usable = avoidTolls ? routes?.filter { !$0.usesTolls } : routes
            if let usable = usable, !usable.isEmpty {
                done(Answer(routes: usable, tollsUnavoidable: false))
            } else {
                self.ask(Array(servers.dropFirst()), avoidTolls: avoidTolls, fallback: fallback ?? routes, then: done)
            }
        }
    }
}
