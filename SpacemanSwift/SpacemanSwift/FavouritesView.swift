import ImageIO
import SwiftUI

/// All favourited strips, oldest first: date on the left, preview on the right.
struct FavouritesView: View {
    let favourites: FavouritesStore
    @State private var selected: SelectedDay?

    var body: some View {
        Group {
            if favourites.days.isEmpty {
                ContentUnavailableView(
                    "No Favourites",
                    systemImage: "star",
                    description: Text("Tap the star while reading a strip to save it here.")
                )
            } else {
                List {
                    ForEach(favourites.days, id: \.self) { day in
                        Button { selected = SelectedDay(id: day) } label: {
                            FavouriteRow(day: day, favourites: favourites)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Remove", systemImage: "star.slash", role: .destructive) {
                                favourites.remove(day)
                            }
                        }
                        .contextMenu {
                            Button("Remove from Favourites", systemImage: "star.slash", role: .destructive) {
                                favourites.remove(day)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Favourites")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $selected) { selection in
            NavigationStack {
                FavouriteStripView(day: selection.id, favourites: favourites)
            }
        }
    }
}

private struct SelectedDay: Identifiable { let id: Date }

private struct FavouriteRow: View {
    let day: Date
    let favourites: FavouritesStore
    @State private var thumbnail: CGImage?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.headline)
                Text(day.formatted(.dateTime.year()))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(day.formatted(.dateTime.weekday(.wide)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Group {
                if let thumbnail {
                    Image(decorative: thumbnail, scale: 1)
                        .resizable()
                        .scaledToFit()
                } else {
                    Color.secondary.opacity(0.15)
                }
            }
            .frame(width: 180, height: 80)
            .clipShape(.rect(cornerRadius: 6))
        }
        .padding(.vertical, 4)
        .task(id: day) {
            thumbnail = await favourites.image(for: day, maxPixelSize: 600)
        }
    }
}

/// A single favourite with free pinch / pan / double-tap zoom and a favourite toggle.
private struct FavouriteStripView: View {
    let day: Date
    let favourites: FavouritesStore
    @State private var image: CGImage?
    /// Kept so the strip can be re-favourited after being removed without needing the network.
    @State private var data: Data?
    @State private var zoom: CGFloat = 1
    @State private var swipeOffset: CGFloat = 0
    @State private var missing = false
    @Environment(\.dismiss) private var dismiss

    private var isZoomed: Bool { zoom > 1 }
    private var isFavourite: Bool { favourites.isFavourite(day) }

    var body: some View {
        Group {
            if let image {
                ZoomableView(scale: $zoom, swipeOffset: $swipeOffset, canSwipe: { _ in false }) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                }
            } else if missing {
                ContentUnavailableView("Strip Unavailable", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .navigationTitle(day.formatted(date: .long, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(isZoomed ? .hidden : .automatic, for: .navigationBar)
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
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Close", systemImage: "xmark") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(isFavourite ? "Remove Favourite" : "Add Favourite",
                       systemImage: isFavourite ? "star.fill" : "star") {
                    toggle()
                }
                .disabled(data == nil)
            }
        }
        .task {
            guard let loaded = await favourites.data(for: day),
                  let source = CGImageSourceCreateWithData(loaded as CFData, nil),
                  let decoded = StripCache.decode(source, maxPixelSize: nil)
            else { missing = true; return }
            data = loaded
            image = decoded
        }
    }

    private func toggle() {
        if isFavourite {
            favourites.remove(day)
        } else if let data {
            Task { await favourites.add(day, data: data) }
        }
    }
}
