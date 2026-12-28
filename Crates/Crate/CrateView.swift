import SwiftUI

/// A crate written ahead of time, which may still be filling.
struct RecipeCrateView: View {
    let store: CrateStore

    var body: some View {
        CrateView(id: "recipe-" + store.recipe.id, name: store.recipe.name, detail: store.recipe.detail, albums: store.albums,
                  isFilling: store.isFilling, problem: store.problem) { Task { await store.fill() } }
            // An opened crate doesn't wait its turn in the background.
            .onAppear { Task { await store.fill() } }
    }
}

/// One crate, as a wall of covers or a bin to flip through. Past its end, Keep digging takes over.
struct CrateView: View {
    let id: String
    let name: String
    let detail: String
    let albums: [CrateAlbum]
    var isFilling = false
    var problem: String?
    var retry: () -> Void = {}
    @Environment(AppModel.self) private var model
    @State private var isFlipping = LaunchOptions.startsInFlip
    /// Where you are in the bin. Kept here so the wall doesn't lose your place.
    @State private var flipIndex = 0
    /// On while only unheard albums show.
    @State private var filter: HeardFilter?
    #if DEBUG
    @State private var showsFirstAlbum = false
    #endif

    /// How close to the end digging starts.
    private static let digAhead = 10

    var body: some View {
        let digger = model.digger(for: id)
        let inCrate = Set(albums.map(\.id))
        let shown = unheard(albums)
        let dug = unheard(digger.found.filter { !inCrate.contains($0.id) })
        Group {
            if albums.isEmpty {
                emptyState
            } else if isFlipping {
                flip(shown, dug, digger)
            } else {
                wall(shown, dug, digger)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .navigationTitle(!isFlipping ? "" : flipIndex >= shown.count && !dug.isEmpty ? "Keep digging" : name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isFlipping {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Unheard only", systemImage: "line.3.horizontal.decrease.circle" + (filter == nil ? "" : ".fill")) { toggleFilter() }
                        .accessibilityAddTraits(filter == nil ? [] : .isSelected)
                    Button("Show the wall", systemImage: "square.grid.2x2") { isFlipping = false }
                }
            }
        }
        .background { ContentSwipeBack(isOn: !isFlipping) }
        // Switched on before your plays had arrived: use them now that they're here.
        .onChange(of: model.heard.isUpToDate) {
            if filter != nil { filter = HeardFilter(record: model.heard.record) }
        }
        #if DEBUG
        // Set once: a constant binding would present again each time the crate grows.
        .onChange(of: albums.isEmpty, initial: true) { _, isEmpty in
            guard !isEmpty else { return }
            if LaunchOptions.opensAlbum { showsFirstAlbum = true }
            if LaunchOptions.startsUnheard, filter == nil { toggleFilter() }
        }
        .onChange(of: albums.count, initial: true) { _, count in
            if LaunchOptions.startsAtEnd, count > 0 { flipIndex = count - 1 }
        }
        .navigationDestination(isPresented: $showsFirstAlbum) {
            if let album = albums.first { AlbumView(album: album) }
        }
        #endif
    }

    // MARK: Unheard only

    private func unheard(_ albums: [CrateAlbum]) -> [CrateAlbum] {
        guard let filter else { return albums }
        return albums.filter { !filter.isHeard($0) }
    }

    /// The filter works from what was heard when it was switched on, so covers don't vanish mid-browse.
    private func toggleFilter() {
        filter = filter == nil ? HeardFilter(record: model.heard.record) : nil
        flipIndex = 0
    }

    // MARK: Keep digging

    private func dig(_ digger: Digger, isRetry: Bool = false) {
        // Not while filling: the crate's own albums come first.
        guard !isFilling else { return }
        let albums = albums, heard = model.heard.record
        Task { await digger.dig(from: albums, heard: heard, isRetry: isRetry) }
    }

    // MARK: Flip through

    @ViewBuilder private func flip(_ shown: [CrateAlbum], _ dug: [CrateAlbum], _ digger: Digger) -> some View {
        let all = shown + dug
        Group {
            if all.isEmpty {
                VStack(spacing: 16) {
                    Text("You've heard everything in this crate.").font(Theme.font(20, .title3))
                    DigFooter(digger: digger) { dig(digger, isRetry: true) }
                }
                .multilineTextAlignment(.center)
                .padding(32)
            } else {
                FlipView(albums: all, index: $flipIndex)
            }
        }
        .task(id: DigCue(place: flipIndex, count: all.count, isDigging: digger.isDigging, isFilling: isFilling)) {
            if flipIndex >= all.count - Self.digAhead { dig(digger) }
        }
    }

    // MARK: The wall

    private func wall(_ shown: [CrateAlbum], _ dug: [CrateAlbum], _ digger: Digger) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(Theme.font(32, .largeTitle))
                Text(detail).font(Theme.font(17, .body)).foregroundStyle(Theme.muted)
                HStack(spacing: 10) {
                    Button("Flip through") { isFlipping = true }.buttonStyle(.primaryLabel)
                    Button { toggleFilter() } label: {
                        Label("Unheard only", systemImage: filter == nil ? "circle" : "checkmark.circle.fill")
                    }
                    .buttonStyle(.paperLabel)
                    .accessibilityAddTraits(filter == nil ? [] : .isSelected)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 14)
                if shown.isEmpty {
                    Text("You've heard everything in this crate.").font(Theme.font(17, .body)).padding(.top, 18)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 3), GridItem(.flexible())], spacing: 3) {
                Section {
                    covers(shown) { if $0 >= shown.count - Self.digAhead { dig(digger) } }
                }
                Section {
                    covers(dug) { if $0 >= dug.count - Self.digAhead { dig(digger) } }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep digging").font(Theme.font(24, .title2)).accessibilityAddTraits(.isHeader)
                        Text("Albums that go with this crate").font(Theme.font(15, .callout)).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 26)
                    .padding(.bottom, 12)
                } footer: {
                    DigFooter(digger: digger) { dig(digger, isRetry: true) }
                        .padding(28)
                        // While the footer is in sight there's room for more.
                        .task(id: DigCue(place: 0, count: digger.found.count, isDigging: digger.isDigging, isFilling: isFilling)) {
                            dig(digger)
                        }
                }
            }
        }
    }

    private func covers(_ list: [CrateAlbum], appeared: @escaping (Int) -> Void) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { index, album in
            NavigationLink(value: album) { CoverView(album: album, size: .wall) }
                .buttonStyle(.plain)
                .onAppear {
                    CoverStore.shared.prefetch(list.dropFirst(index + 1).prefix(10), size: .wall)
                    appeared(index)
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

/// When any of these change, it's time to check whether to dig.
private struct DigCue: Equatable { var place: Int; var count: Int; var isDigging: Bool; var isFilling: Bool }

/// What's happening at the bottom of the bin.
private struct DigFooter: View {
    let digger: Digger
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if digger.couldNotReach {
                Text("Couldn't reach Apple Music to dig further.")
                Button("Try again", action: retry).buttonStyle(.primaryLabel)
            } else if digger.reachedEnd {
                Text("That's the bottom of this bin.")
            } else {
                ProgressView("Digging")
            }
        }
        .font(Theme.font(16, .body))
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity)
    }
}

/// Remembers its answers, because comparing names is too slow to repeat on every redraw.
@MainActor
private final class HeardFilter {
    private let record: HeardRecord
    private var answers: [String: Bool] = [:]

    init(record: HeardRecord) { self.record = record }

    func isHeard(_ album: CrateAlbum) -> Bool {
        if let answer = answers[album.id] { return answer }
        let answer = record.isHeard(album)
        answers[album.id] = answer
        return answer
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
