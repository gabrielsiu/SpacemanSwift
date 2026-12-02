import SwiftUI

struct ContentView: View {
    @State private var model = ComicViewModel()
    @State private var notifications = NotificationSettings()
    @State private var favourites = FavouritesStore()
    @State private var savingFavourite = false
    @State private var showingFavourites = false
    @State private var showingSettings = false
    @State private var showingDatePicker = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var zoom: CGFloat = 1
    @State private var swipeOffset: CGFloat = 0

    private var isZoomed: Bool { zoom > 1 }

    var body: some View {
        NavigationStack {
            comic
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
                .navigationTitle(model.date.formatted(date: .long, time: .omitted))
                .navigationBarTitleDisplayMode(.inline)
                .toolbarVisibility(isZoomed ? .hidden : .automatic, for: .navigationBar, .bottomBar)
                .statusBarHidden(isZoomed)
                .animation(.easeInOut(duration: 0.2), value: isZoomed)
                .overlay(alignment: .bottom) {
                    if isZoomed {
                        Button {
                            withAnimation(.snappy) { zoom = 1 }
                        } label: {
                            Label("Reset Zoom", systemImage: "arrow.down.right.and.arrow.up.left")
                                .padding(.horizontal, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .padding(.bottom, 24)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .navigationDestination(isPresented: $showingFavourites) {
                    FavouritesView(favourites: favourites)
                }
                .navigationDestination(isPresented: $showingSettings) {
                    SettingsView(notifications: notifications, cache: model.cache)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Pick Date", systemImage: "calendar") { showingDatePicker = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("More", systemImage: "ellipsis") {
                            Button("Favourites", systemImage: "star") { showingFavourites = true }
                            Button("Settings", systemImage: "gearshape") { showingSettings = true }
                        }
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button("Previous Day", systemImage: "chevron.left") { model.step(by: -1) }
                            .disabled(!model.canGoBack)
                        Spacer()
                        Button("Today") { model.goToToday() }
                            .disabled(model.isToday)
                        let isFavourite = favourites.isFavourite(model.date)
                        Button(isFavourite ? "Remove Favourite" : "Add Favourite",
                               systemImage: isFavourite ? "star.fill" : "star") {
                            toggleFavourite()
                        }
                        .disabled(savingFavourite || (!isFavourite && !isLoaded))
                        Spacer()
                        Button("Next Day", systemImage: "chevron.right") { model.step(by: 1) }
                            .disabled(!model.canGoForward)
                    }
                }
        }
        .task(id: model.date) {
            zoom = 1
            await model.load()
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-check when returning to the app while today's strip was still missing.
            if phase == .active, case .notPublished = model.state { Task { await model.load() } }
        }
        .sheet(isPresented: $showingDatePicker) {
            DatePickerSheet(model: model)
        }
        .alert("Couldn't Save Favourite", isPresented: Binding(
            get: { favourites.failure != nil },
            set: { if !$0 { favourites.dismissFailure() } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(favourites.failure ?? "")
        }
    }

    private var isLoaded: Bool {
        if case .loaded = model.state { true } else { false }
    }

    private func toggleFavourite() {
        let day = model.date
        if favourites.isFavourite(day) {
            favourites.remove(day)
            return
        }
        savingFavourite = true
        Task {
            // Saves the original-resolution bytes (from the strip cache when present).
            await favourites.add(day, from: model.cache)
            savingFavourite = false
        }
    }

    @ViewBuilder
    private var comic: some View {
        switch model.state {
        case .loading:
            ProgressView()
        case .notPublished:
            ContentUnavailableView {
                Label("Not Published Yet", systemImage: "clock")
            } description: {
                Text("Today's strip isn't available yet. Check back later, or read yesterday's in the meantime.")
            } actions: {
                Button("Check Again") { Task { await model.load() } }
                Button("Yesterday's Strip") { model.step(by: -1) }
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't Load Strip", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await model.load() } }
            }
        case .loaded(let image):
            ZoomableView(scale: $zoom, swipeOffset: $swipeOffset,
                         canSwipe: canSwipe, onSwipe: handleSwipe) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
            }
            .id(model.date) // reset zoom for each new strip
            .onAppear {
                // After a committed swipe the new strip starts off-screen; slide it in.
                if swipeOffset != 0 { withAnimation(.snappy) { swipeOffset = 0 } }
            }
        }
    }

    // Swipe right = reveal the previous (older) day, like turning a page back.
    private func canSwipe(_ direction: SwipeDirection) -> Bool {
        direction == .right ? model.canGoBack : model.canGoForward
    }

    private func handleSwipe(_ direction: SwipeDirection) {
        // The old strip is fully off-screen; park the next one on the opposite side
        // so it slides in once loaded (see onAppear above).
        swipeOffset = direction == .right ? -screenWidth : screenWidth
        model.step(by: direction == .right ? -1 : 1)
    }

    private var screenWidth: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen.bounds.width }.first ?? 400
    }
}

private struct DatePickerSheet: View {
    var model: ComicViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Date

    init(model: ComicViewModel) {
        self.model = model
        _selection = State(initialValue: model.date)
    }

    var body: some View {
        NavigationStack {
            DatePicker("Date", selection: $selection,
                       in: model.earliest...model.today, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle("Go to Date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Go") { model.select(selection); dismiss() }
                    }
                }
            Spacer()
        }
        .presentationDetents([.medium, .large])
    }
}
