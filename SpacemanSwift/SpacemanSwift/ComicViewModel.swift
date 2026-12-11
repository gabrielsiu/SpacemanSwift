import CoreGraphics
import Foundation
import Observation

@Observable
final class ComicViewModel {
    enum State {
        case loading
        case loaded(CGImage)
        /// Today's strip isn't on GoComics yet; it may appear at any point during the day.
        case notPublished
        case failed(String)
    }

    private(set) var state: State = .loading
    var date: Date = Calendar.current.startOfDay(for: .now)

    /// What "today" was when last checked, to notice the day changing while suspended.
    private var lastKnownToday: Date = Calendar.current.startOfDay(for: .now)

    let cache = StripCache(service: ComicService())

    var today: Date { Calendar.current.startOfDay(for: .now) }
    var earliest: Date { ComicService.firstStripDate }
    var canGoBack: Bool { date > earliest }
    var canGoForward: Bool { date < today }
    var isToday: Bool { Calendar.current.isDate(date, inSameDayAs: today) }

    func load() async {
        state = .loading
        do {
            let image = try await cache.image(for: date)
            state = .loaded(image)
        } catch is CancellationError {
            // A newer load replaced this one; leave state to it.
        } catch ComicError.notPublishedYet {
            state = .notPublished
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func step(by days: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: days, to: date) else { return }
        select(next)
    }

    func select(_ newDate: Date) {
        let day = Calendar.current.startOfDay(for: newDate)
        date = min(max(day, earliest), today)
    }

    func goToToday() { select(today) }

    /// If the day has changed and the reader was on "today", moves them to the new day.
    /// Returns whether the shown date changed.
    @discardableResult
    func advanceIfNewDay() -> Bool {
        let previous = lastKnownToday
        lastKnownToday = today
        guard previous != today, date == previous else { return false }
        date = today
        return true
    }
}
