import Foundation

/// Requests to the free map servers. They ask every app to name itself.
enum Net {
    private static let session: URLSession = {
        let setup = URLSessionConfiguration.default
        setup.timeoutIntervalForRequest = 15
        setup.timeoutIntervalForResource = 40
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        setup.httpAdditionalHeaders = ["User-Agent": "Kudari/\(version) (iOS; com.kudari.ios)"]
        return URLSession(configuration: setup)
    }()

    /// Gives the answer's body, or nil when there was none. `done` runs in the background.
    @discardableResult
    static func fetch(_ request: URLRequest, then done: @escaping (Data?) -> Void) -> URLSessionTask {
        let task = session.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let error = error as NSError?, error.code != NSURLErrorCancelled {
                NSLog("Kudari request to %@ failed: %@", request.url?.host ?? "?", error.localizedDescription)
            }
            done((200..<300).contains(status) ? data : nil)
        }
        task.resume()
        return task
    }
}
