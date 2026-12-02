import SwiftUI
import WidgetKit

@main
struct SpacemanSwiftWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodaysStripWidget()
    }
}

// MARK: - Entry

struct StripEntry: TimelineEntry {
    enum Content {
        /// Today's strip hasn't been fetched yet (first load, or a new day just began).
        case notFetched
        /// GoComics hasn't published today's strip yet.
        case notPublished
        case strip(CGImage)
        /// Today's strip has never been fetched and the latest attempt failed.
        case failed(String)
    }

    let date: Date
    let content: Content
}

// MARK: - Provider

struct StripProvider: TimelineProvider {
    /// How soon to retry after a failed fetch.
    private static let retryInterval: TimeInterval = 15 * 60
    /// How soon to re-check while today's strip isn't published yet (it can appear any time).
    private static let unpublishedRetryInterval: TimeInterval = 5 * 60

    /// Widgets have a small memory budget and Sunday strips are huge, so decode downscaled.
    private static let maxPixelSize = 1600

    private let cache = StripCache()

    func placeholder(in context: Context) -> StripEntry {
        StripEntry(date: .now, content: .notFetched)
    }

    func getSnapshot(in context: Context, completion: @escaping (StripEntry) -> Void) {
        let today = Calendar.current.startOfDay(for: .now)
        let content = cache.cachedImage(for: today, maxPixelSize: Self.maxPixelSize).map(StripEntry.Content.strip) ?? .notFetched
        completion(StripEntry(date: .now, content: content))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StripEntry>) -> Void) {
        Task {
            let now = Date()
            let today = Calendar.current.startOfDay(for: now)
            let midnight = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(86_400)

            // `image(for:)` returns the cached strip without touching the network, so once
            // today's strip has been fetched it is shown for the rest of the day no matter
            // what the network does.
            do {
                let image = try await cache.image(for: today, maxPixelSize: Self.maxPixelSize)
                completion(Timeline(
                    entries: [
                        StripEntry(date: now, content: .strip(image)),
                        // Yesterday's strip must not linger as "today's" after midnight.
                        StripEntry(date: midnight, content: .notFetched),
                    ],
                    policy: .after(midnight)))
            } catch ComicError.notPublishedYet {
                completion(Timeline(
                    entries: [
                        StripEntry(date: now, content: .notPublished),
                        StripEntry(date: midnight, content: .notFetched),
                    ],
                    policy: .after(min(now.addingTimeInterval(Self.unpublishedRetryInterval), midnight))))
            } catch {
                completion(Timeline(
                    entries: [
                        StripEntry(date: now, content: .failed(error.localizedDescription)),
                        StripEntry(date: midnight, content: .notFetched),
                    ],
                    policy: .after(min(now.addingTimeInterval(Self.retryInterval), midnight))))
            }
        }
    }
}

// MARK: - Views

struct StripWidgetView: View {
    let entry: StripEntry

    var body: some View {
        content
            .containerBackground(for: .widget) {
                if case .strip = entry.content {
                    Color.white // strips are drawn on white; blend the edges in
                } else {
                    Rectangle().fill(.background)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.content {
        case .strip(let image):
            Image(decorative: image, scale: 1)
                .resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(4)
                .accessibilityLabel("Today's Calvin and Hobbes strip")
        case .notFetched:
            message(symbol: "arrow.down.circle", title: "Today's Calvin and Hobbes Strip",
                    detail: "Fetching today's strip, it will appear here shortly.")
        case .notPublished:
            message(symbol: "clock", title: "Not Published Yet",
                    detail: "Today's strip isn't out yet. It will appear here once it's published.")
        case .failed(let reason):
            message(symbol: "wifi.exclamationmark", title: "Couldn't load today's strip",
                    detail: reason + " Will retry soon.")
        }
    }

    private func message(symbol: String, title: String, detail: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
    }
}

// MARK: - Widget

struct TodaysStripWidget: Widget {
    let kind = "TodaysStripWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StripProvider()) { entry in
            StripWidgetView(entry: entry)
        }
        .configurationDisplayName("Today's Strip")
        .description("Read today's Calvin and Hobbes strip.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

#Preview("Strip", as: .systemMedium) {
    TodaysStripWidget()
} timeline: {
    StripEntry(date: .now, content: .notFetched)
    StripEntry(date: .now, content: .notPublished)
    StripEntry(date: .now, content: .failed("The Internet connection appears to be offline."))
}
