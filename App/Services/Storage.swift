import Foundation
import KudariCore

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
        do { return try JSONDecoder().decode(type, from: data) } catch {
            NSLog("Kudari could not read %@: %@", url.lastPathComponent, "\(error)")
            keepCopy(of: url)
            return nil
        }
    }

    /// Reads a list and leaves out only the entries that can't be read.
    static func readList<T: Decodable>(_ type: T.Type, from url: URL) -> [T] {
        guard let list = read(LossyList<T>.self, from: url) else { return [] }
        if list.skipped > 0 {
            NSLog("Kudari could not read %d entries of %@", list.skipped, url.lastPathComponent)
            keepCopy(of: url)
        }
        return list.items
    }

    /// The next save replaces a file that couldn't be read, so its contents are put aside first.
    private static func keepCopy(of url: URL) {
        try? FileManager.default.copyItem(at: url, to: url.appendingPathExtension("unreadable"))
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
