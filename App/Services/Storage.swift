import Foundation

/// Where the app keeps its own files.
enum Storage {
    static func folder(_ name: String, in directory: FileManager.SearchPathDirectory = .applicationSupportDirectory) -> URL {
        let files = FileManager.default
        let base = files.urls(for: directory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
        try? files.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Writes the whole file or nothing. It stays writable while the phone is locked, because
    /// drives are saved with the screen off.
    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// A file to hand to the share sheet.
    static func shareable(_ data: Data, name: String) throws -> URL {
        let safe = name.map { $0.isLetter || $0.isNumber || " -_.,".contains($0) ? $0 : "-" }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(String(safe))
        try data.write(to: url, options: .atomic)
        return url
    }
}
