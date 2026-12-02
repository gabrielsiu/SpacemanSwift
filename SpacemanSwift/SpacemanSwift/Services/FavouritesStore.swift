import Foundation
import ImageIO
import Observation

/// Strips the reader has marked as favourites. Each one is stored as its original,
/// full-resolution bytes (`strip-yyyy-MM-dd.img`) in its own `Favourites` directory,
/// entirely separate from `StripCache`, so clearing the cache never touches them.
/// The directory is the source of truth: a day is a favourite iff its file exists.
@Observable
final class FavouritesStore {
    /// Favourited days, oldest first.
    private(set) var days: [Date] = []
    private var keys: Set<String> = []
    private(set) var failure: String?

    init() { reload() }

    func isFavourite(_ day: Date) -> Bool { keys.contains(StripCache.dayString(day)) }

    func dismissFailure() { failure = nil }

    /// Saves `data` (the strip's original bytes) as a favourite.
    func add(_ day: Date, data: Data) async {
        do {
            try await Task.detached { try Disk.write(data, for: day) }.value
            reload()
        } catch {
            failure = "Couldn't save this strip to your favourites."
        }
    }

    /// Fetches the original strip (from the strip cache or the network) and favourites it.
    func add(_ day: Date, from cache: StripCache) async {
        do {
            let data = try await cache.originalData(for: day)
            await add(day, data: data)
        } catch is CancellationError {
        } catch {
            failure = error.localizedDescription
        }
    }

    func remove(_ day: Date) {
        Disk.remove(day)
        reload()
    }

    /// The saved bytes for a favourited day.
    func data(for day: Date) async -> Data? {
        await Task.detached { Disk.read(day) }.value
    }

    /// A decoded copy of the saved strip; pass `maxPixelSize` for a downscaled thumbnail.
    func image(for day: Date, maxPixelSize: Int? = nil) async -> CGImage? {
        await Task.detached { Disk.image(for: day, maxPixelSize: maxPixelSize) }.value
    }

    private func reload() {
        let found = Disk.allDays()
        days = found
        keys = Set(found.map(StripCache.dayString))
    }

    /// File access, kept off the main actor.
    private nonisolated enum Disk {
        static var directory: URL {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let dir = base.appending(path: "Favourites", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }

        static func fileURL(for day: Date) -> URL {
            directory.appending(path: "strip-\(StripCache.dayString(day)).img")
        }

        static func write(_ data: Data, for day: Date) throws {
            try data.write(to: fileURL(for: day), options: .atomic)
        }

        static func remove(_ day: Date) {
            try? FileManager.default.removeItem(at: fileURL(for: day))
        }

        static func read(_ day: Date) -> Data? {
            try? Data(contentsOf: fileURL(for: day))
        }

        static func image(for day: Date, maxPixelSize: Int?) -> CGImage? {
            guard let source = CGImageSourceCreateWithURL(fileURL(for: day) as CFURL, nil) else { return nil }
            return StripCache.decode(source, maxPixelSize: maxPixelSize)
        }

        static func allDays() -> [Date] {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil)) ?? []
            let formatter = DateFormatter()
            formatter.calendar = .gregorian
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return files.compactMap { file -> Date? in
                let name = file.deletingPathExtension().lastPathComponent
                guard name.hasPrefix("strip-") else { return nil }
                return formatter.date(from: String(name.dropFirst("strip-".count)))
            }
            .sorted()
        }
    }
}
