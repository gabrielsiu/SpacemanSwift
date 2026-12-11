import Foundation
import ImageIO

/// On-disk cache of every strip that has been viewed, the original image bytes per day (`strip-yyyy-MM-dd.img`).
/// Used by the app for any strip the reader opens and by the widget for today's strip, so a strip
/// is only ever downloaded once.
nonisolated struct StripCache {
    var service: ComicService

    init(service: ComicService = ComicService(session: ComicService.makeSession(waitsForConnectivity: false))) {
        self.service = service
    }

    private var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // The unversioned folder may hold a previous day's strip saved under a newer date.
        try? FileManager.default.removeItem(at: base.appending(path: "Strips", directoryHint: .isDirectory))
        let dir = base.appending(path: "Strips-v2", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func fileURL(for day: Date) -> URL {
        directory.appending(path: "strip-\(Self.dayString(day)).img")
    }

    static func dayString(_ day: Date) -> String {
        let f = DateFormatter()
        f.calendar = .gregorian
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: day)
    }

    /// The cached strip for exactly this day, if one was ever fetched. Pass `maxPixelSize` to
    /// decode a downscaled version straight from disk (e.g. for the widget's small memory budget);
    /// `nil` decodes the original resolution.
    func cachedImage(for day: Date, maxPixelSize: Int? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(fileURL(for: day) as CFURL, nil) else { return nil }
        return Self.decode(source, maxPixelSize: maxPixelSize)
    }

    /// Returns the cached strip for `day`, downloading (and caching) it only if there isn't one.
    /// The original bytes are what's cached; `maxPixelSize` only affects the returned image.
    @concurrent
    func image(for day: Date, maxPixelSize: Int? = nil) async throws -> CGImage {
        if let cached = cachedImage(for: day, maxPixelSize: maxPixelSize) { return cached }

        let imageURL = try await service.imageURL(for: day)
        var request = URLRequest(url: imageURL)
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ComicError.server(http.statusCode)
        }
        // Validate before caching so a bad response is never stored.
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = Self.decode(source, maxPixelSize: maxPixelSize)
        else { throw ComicError.parseFailed }
        try? data.write(to: fileURL(for: day), options: .atomic)
        return image
    }

    /// The original, full-resolution bytes for `day`, downloading (and caching) them first if needed.
    @concurrent
    func originalData(for day: Date) async throws -> Data {
        if let data = try? Data(contentsOf: fileURL(for: day)) { return data }
        _ = try await image(for: day)
        guard let data = try? Data(contentsOf: fileURL(for: day)) else { throw ComicError.parseFailed }
        return data
    }

    static func decode(_ source: CGImageSource, maxPixelSize: Int?) -> CGImage? {
        guard let maxPixelSize else { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: Management

    private var files: [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
    }

    /// Total bytes the cached strips occupy on disk.
    func totalSize() -> Int64 {
        files.reduce(0) { total, file in
            total + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Deletes every cached strip except today's, which the widget depends on.
    func clear(keeping today: Date = Calendar.current.startOfDay(for: .now)) {
        let keep = fileURL(for: today)
        for file in files where file != keep { try? FileManager.default.removeItem(at: file) }
    }
}
