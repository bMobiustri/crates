import SwiftUI

/// A crate written ahead of time, which may still be filling.
struct RecipeCrateView: View {
    let store: CrateStore

    var body: some View {
        CrateView(name: store.recipe.name, detail: store.recipe.detail, albums: store.albums,
                  problem: store.problem) { Task { await store.fill() } }
    }
}

/// One crate, as a wall of covers or a bin to flip through.
struct CrateView: View {
    let name: String
    let detail: String
    let albums: [CrateAlbum]
    var problem: String?
    var retry: () -> Void = {}
    @State private var isFlipping = LaunchOptions.startsInFlip
    /// Where you are in the bin. Kept here so the wall doesn't lose your place.
    @State private var flipIndex = 0
    #if DEBUG
    @State private var showsFirstAlbum = false
    #endif

    var body: some View {
        Group {
            if albums.isEmpty {
                emptyState
            } else if isFlipping {
                FlipView(albums: albums, index: $flipIndex)
            } else {
                wall
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .navigationTitle(isFlipping ? name : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isFlipping {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Show the wall", systemImage: "square.grid.2x2") { isFlipping = false }
                }
            }
        }
        .background { ContentSwipeBack(isOn: !isFlipping) }
        #if DEBUG
        // Set once: a constant binding would present again each time the crate grows.
        .onChange(of: albums.isEmpty, initial: true) { _, isEmpty in
            if LaunchOptions.opensAlbum, !isEmpty { showsFirstAlbum = true }
        }
        .navigationDestination(isPresented: $showsFirstAlbum) {
            if let album = albums.first { AlbumView(album: album) }
        }
        #endif
    }

    private var wall: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(Theme.font(32, .largeTitle))
                Text(detail).font(Theme.font(17, .body)).foregroundStyle(Theme.muted)
                Button("Flip through") { isFlipping = true }
                    .buttonStyle(.primaryLabel)
                    .padding(.top, 14)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 3), GridItem(.flexible())], spacing: 3) {
                ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                    NavigationLink(value: album) { CoverView(album: album, size: .wall) }
                        .buttonStyle(.plain)
                        .onAppear { CoverStore.shared.prefetch(albums.dropFirst(index + 1).prefix(10), size: .wall) }
                }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if let problem {
            VStack(spacing: 16) {
                Text("Couldn't fill this crate").font(Theme.font(22, .title2))
                Text(problem).font(Theme.font(16, .body)).foregroundStyle(Theme.muted)
                Button("Try again") { retry() }.buttonStyle(.primaryLabel)
            }
            .multilineTextAlignment(.center)
            .padding(32)
        } else {
            ProgressView("Filling the crate").font(Theme.font(16, .body))
        }
    }
}

/// iOS lets you swipe right anywhere to go back, which would fight with flipping to the previous
/// record. This turns that off while flipping; swiping from the screen's edge still goes back.
private struct ContentSwipeBack: UIViewControllerRepresentable {
    let isOn: Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.isOn = isOn }

    final class Controller: UIViewController {
        var isOn = true { didSet { apply(isOn) } }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply(isOn)
        }

        override func viewWillDisappear(_ animated: Bool) {
            apply(true)
            super.viewWillDisappear(animated)
        }

        private func apply(_ value: Bool) {
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = value
        }
    }
}
