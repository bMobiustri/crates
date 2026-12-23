import SwiftUI

/// One crate, as a wall of covers or a bin to flip through.
struct CrateView: View {
    let store: CrateStore
    @State private var isFlipping = LaunchOptions.startsInFlip
    /// Where you are in the bin. Kept here so the wall doesn't lose your place.
    @State private var flipIndex = 0
    #if DEBUG
    @State private var showsFirstAlbum = false
    #endif

    var body: some View {
        Group {
            if store.albums.isEmpty {
                emptyState
            } else if isFlipping {
                FlipView(albums: store.albums, index: $flipIndex)
            } else {
                wall
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .navigationTitle(isFlipping ? store.recipe.name : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isFlipping {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Show the wall", systemImage: "square.grid.2x2") { isFlipping = false }
                }
            }
        }
        .toolbarVisibility(isFlipping ? .visible : .hidden, for: .navigationBar)
        // Not .task: opening an album would cancel a crate that's still filling.
        .onAppear { Task { await store.fill() } }
        #if DEBUG
        // Set once: a constant binding would present again each time the crate grows.
        .onChange(of: store.albums.isEmpty, initial: true) { _, isEmpty in
            if LaunchOptions.opensAlbum, !isEmpty { showsFirstAlbum = true }
        }
        .navigationDestination(isPresented: $showsFirstAlbum) {
            if let album = store.albums.first { AlbumView(album: album) }
        }
        #endif
    }

    private var wall: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(store.recipe.name).font(Theme.font(32, .largeTitle))
                Text(store.recipe.detail).font(Theme.font(17, .body)).foregroundStyle(Theme.muted)
                Button("Flip through") { isFlipping = true }
                    .buttonStyle(.primaryLabel)
                    .padding(.top, 14)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 3), GridItem(.flexible())], spacing: 3) {
                ForEach(Array(store.albums.enumerated()), id: \.element.id) { index, album in
                    NavigationLink(value: album) { CoverView(album: album, size: .wall) }
                        .buttonStyle(.plain)
                        .onAppear { CoverStore.shared.prefetch(store.albums.dropFirst(index + 1).prefix(10), size: .wall) }
                }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if let problem = store.problem {
            VStack(spacing: 16) {
                Text("Couldn't fill this crate").font(Theme.font(22, .title2))
                Text(problem).font(Theme.font(16, .body)).foregroundStyle(Theme.muted)
                Button("Try again") { Task { await store.fill() } }.buttonStyle(.primaryLabel)
            }
            .multilineTextAlignment(.center)
            .padding(32)
        } else {
            ProgressView("Filling the crate").font(Theme.font(16, .body))
        }
    }
}
