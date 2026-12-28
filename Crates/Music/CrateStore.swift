import Foundation
import Observation

/// What the phone remembers about a crate, so it opens instantly next time.
struct CrateMemory: Codable, Equatable {
    var matches: [String: CrateAlbum] = [:]
    /// Albums Apple Music didn't have, and when that was checked.
    var misses: [String: Date] = [:]

    static let retryMissesAfter: TimeInterval = 7 * 24 * 60 * 60

    /// The recipe's albums in order, without gaps or repeats.
    func albums(in recipe: [RecipeAlbum]) -> [CrateAlbum] {
        var seen = Set<String>()
        return recipe.compactMap { matches[$0.key] }.filter { seen.insert($0.id).inserted }
    }

    func needsLookup(_ album: RecipeAlbum, now: Date = .now) -> Bool {
        // Matches saved by the first version don't say how many tracks there are, so they're looked up again.
        if matches[album.key]?.tracks != nil { return false }
        guard let checked = misses[album.key] else { return true }
        return now.timeIntervalSince(checked) > Self.retryMissesAfter
    }
}

/// Fills one crate: from memory first, then by matching the rest to Apple Music.
@MainActor
@Observable
final class CrateStore {
    let recipe: CrateRecipe
    /// Kept apart from the IDs of Apple's lists.
    var crateID: String { "recipe-" + recipe.id }
    private(set) var albums: [CrateAlbum] = []
    private(set) var isFilling = false
    private(set) var problem: String?
    /// True when the last fill couldn't reach Apple Music for some albums.
    private(set) var hadFailures = false

    @ObservationIgnored private let source: any AlbumSource
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var memory = CrateMemory()

    private enum Lookup: Sendable {
        case found(CrateAlbum), missing, failed(String)
    }

    init(recipe: CrateRecipe, source: any AlbumSource, remembers: Bool) {
        self.recipe = recipe
        self.source = source
        file = remembers
            ? URL.applicationSupportDirectory.appending(path: "Crates/\(recipe.id).json")
            : nil
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(CrateMemory.self, from: data) {
            memory = saved
            albums = saved.albums(in: recipe.albums)
        }
    }

    var needsFilling: Bool { recipe.albums.contains { memory.needsLookup($0) } }

    /// `lookups` is how many albums to ask about at once.
    func fill(lookups: Int = 6) async {
        guard !isFilling else { return }
        let wanted = recipe.albums.filter { memory.needsLookup($0) }
        guard !wanted.isEmpty else { return }
        isFilling = true
        problem = nil
        defer { isFilling = false }

        // Only a crate that starts empty grows on screen, and only from the end, so covers
        // never shift under your thumb. Later finds are saved and appear on the next launch.
        let growsOnScreen = albums.isEmpty
        var settled = Set(recipe.albums.map(\.key)).subtracting(wanted.map(\.key))
        var firstFailure: String?
        let source = source

        await withTaskGroup(of: (RecipeAlbum, Lookup).self) { group in
            var queue = wanted.makeIterator()
            func startNext() {
                guard let album = queue.next() else { return }
                group.addTask { (album, await Self.lookUp(album, in: source)) }
            }
            for _ in 0..<lookups { startNext() }

            while let (album, result) = await group.next() {
                if Task.isCancelled { group.cancelAll(); break }
                switch result {
                case .found(let match):
                    memory.matches[album.key] = match
                    memory.misses[album.key] = nil
                case .missing:
                    memory.misses[album.key] = .now
                case .failed(let message):
                    firstFailure = firstFailure ?? message
                }
                settled.insert(album.key)
                if growsOnScreen {
                    let ready = Array(recipe.albums.prefix { settled.contains($0.key) })
                    let next = memory.albums(in: ready)
                    // In batches, so the wall isn't redrawn for every single album.
                    if next.count >= albums.count + 8 { albums = next }
                }
                startNext()
            }
        }
        let filled = memory.albums(in: recipe.albums)
        if growsOnScreen || filled.map(\.id) == albums.map(\.id) { albums = filled }
        hadFailures = firstFailure != nil
        if albums.isEmpty { problem = firstFailure ?? "Apple Music didn't have any of these albums." }
        save()
    }

    /// One retry covers a dropped connection.
    private nonisolated static func lookUp(_ album: RecipeAlbum, in source: any AlbumSource) async -> Lookup {
        for attempt in 0..<2 {
            do {
                if let match = try await source.album(for: album) { return .found(match) }
                return .missing
            } catch {
                if attempt == 1 || Task.isCancelled { return .failed(error.localizedDescription) }
                try? await Task.sleep(for: .milliseconds(600))
            }
        }
        return .missing
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(memory) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

/// All the crates written ahead of time. They fill one after another in the background.
@MainActor
final class RecipeShelf {
    let stores: [CrateStore]
    /// Told whenever a crate has filled.
    var onChange: () -> Void = {}
    private var isWorking = false

    init(recipes: [CrateRecipe] = CrateRecipe.all, source: any AlbumSource, remembers: Bool) {
        stores = recipes.map { CrateStore(recipe: $0, source: source, remembers: remembers) }
    }

    func store(_ id: String) -> CrateStore? { stores.first { $0.recipe.id == id } }

    /// The crates that stand in an aisle. Some stand under their genre too.
    func stores(in aisle: Aisle) -> [CrateStore] {
        switch aisle {
        case .genre: stores.filter { $0.recipe.genre != nil }
        case .scenes:
            // Broad sounds in a fixed order, oldest scene first within each.
            stores.filter { $0.recipe.aisle == .scenes }.sorted { Self.place($0.recipe) < Self.place($1.recipe) }
        default: stores.filter { $0.recipe.aisle == aisle }
        }
    }

    nonisolated static let scenes = ["Rock & Alternative", "Hip-Hop", "Soul & R&B", "Jazz", "Blues", "Folk & Country", "Electronic", "Pop",
                         "Metal", "Around the world"]

    private static func place(_ recipe: CrateRecipe) -> (Int, Int, Int) {
        (scenes.firstIndex(of: recipe.section ?? "") ?? scenes.count, recipe.albums.map(\.year).min() ?? 0, recipe.order)
    }

    /// Three crates for the Floor, different every day.
    func today(_ now: Date = .now) -> [CrateStore] {
        var shuffle = SeededRandom(seed: UInt64(max(0, now.timeIntervalSince1970 / 86_400)))
        return Array(stores.shuffled(using: &shuffle).prefix(3))
    }

    /// Fills the Floor's crates first. Stops after three crates in a row with failures: the connection is
    /// probably down, or Apple wants a rest. The next time the app opens, it carries on.
    func fillAll() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let first = today()
        let rest = stores.filter { store in !first.contains { $0 === store } }
        var failures = 0
        for store in first + rest where store.needsFilling {
            await store.fill(lookups: 4)
            onChange()
            failures = store.hadFailures ? failures + 1 : 0
            if failures == 3 { return }
            if store.hadFailures { try? await Task.sleep(for: .seconds(20)) }
        }
    }
}
