import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Fetches today's strip and keeps the last successfully fetched one on disk, so the widget
/// can keep showing it whatever happens to the network afterwards.
struct StripCache {
    private static let maxPixelSize = 1600

    var service = ComicService(session: ComicService.makeSession(waitsForConnectivity: false))

    private var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appending(path: "Strips", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func fileURL(for day: Date) -> URL {
        let f = DateFormatter()
        f.calendar = .gregorian
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return directory.appending(path: "strip-\(f.string(from: day)).jpg")
    }

    /// The cached strip for exactly this day, if one was ever fetched.
    func cachedImage(for day: Date) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(fileURL(for: day) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Returns the cached strip for `day`, downloading (and caching) it only if there isn't one.
    func image(for day: Date) async throws -> CGImage {
        if let cached = cachedImage(for: day) { return cached }

        let imageURL = try await service.imageURL(for: day)
        var request = URLRequest(url: imageURL)
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ComicError.server(http.statusCode)
        }
        guard let image = Self.downsampled(data) else { throw ComicError.parseFailed }
        store(image, for: day)
        return image
    }

    /// Decode at a bounded size: widgets have a small memory budget and Sunday strips are huge.
    private static func downsampled(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func store(_ image: CGImage, for day: Date) {
        let url = fileURL(for: day)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return }

        // Keep only the newest strip.
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file != url { try? FileManager.default.removeItem(at: file) }
    }
}
