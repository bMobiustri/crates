import Foundation

/// An album in a crate: just enough to draw it and to ask Apple Music to play it.
struct CrateAlbum: Identifiable, Hashable, Codable, Sendable {
    /// Apple Music catalog ID.
    let id: String
    let title: String
    let artist: String
    let year: Int
    /// Apple's artwork address, with `{w}` and `{h}` where the size goes.
    let artwork: String?
    /// The cover's main color as hex. Shown until the cover itself arrives.
    let color: String?
    /// How many tracks it has, for telling whether you've heard it.
    var tracks: Int? = nil
}

struct AlbumTrack: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let disc: Int
    let number: Int
    let duration: TimeInterval?
}

/// A crate written ahead of time: names only, matched to Apple Music on the phone.
struct CrateRecipe: Decodable, Sendable {
    let id: String
    let order: Int
    /// The aisle this crate stands in. Crates without one live only under their genre.
    let aisle: Aisle?
    /// Groups crates on that aisle's page.
    let section: String?
    /// Apple Music's name for the genre whose shelf this crate also stands on.
    let genre: String?
    let name: String
    let detail: String
    let albums: [RecipeAlbum]

    /// Every recipe that ships with the app, in shelf order.
    static let all: [CrateRecipe] = (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
        .compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(CrateRecipe.self, from: data)
        }
        .sorted { $0.order < $1.order }
}

struct RecipeAlbum: Decodable, Hashable, Sendable {
    let artist: String
    let title: String
    let year: Int
    /// Other names Apple Music may file the artist under.
    var aliases: [String]?

    var key: String { "\(artist)|\(title)|\(year)" }
}

/// Where albums come from: Apple Music on a phone, made-up data in the Simulator.
protocol AlbumSource: Sendable {
    /// The Apple Music album for a recipe entry, or nil if there isn't one.
    func album(for recipe: RecipeAlbum) async throws -> CrateAlbum?
    func tracks(of album: CrateAlbum) async throws -> [AlbumTrack]
    /// Everything the Floor's crates are sorted from. `partial` hears about what has arrived so far.
    func pools(partial: @Sendable (Pools) async -> Void) async -> Pools
    /// Albums that go with this one, closest first.
    func related(to album: CrateAlbum) async throws -> [PoolAlbum]
    /// The last tracks played in Apple Music, on any device.
    func recentPlays() async -> [Play]
    /// Every track in the phone's library that has been played.
    func libraryPlays() async -> [Play]
    /// What Apple says is played a lot: heavy rotation and each year's Replay.
    func favorites() async -> [Favorites]
    /// Label, release date and songwriters.
    func sleeveNotes(of album: CrateAlbum) async -> SleeveNotes
    func isInLibrary(_ album: CrateAlbum) async -> Bool
    /// Saves an album or song to the person's Apple Music library.
    func save(_ item: Keepsake) async throws
    /// The person's own playlists.
    func playlists() async throws -> [PlaylistName]
    func add(_ item: Keepsake, to playlist: PlaylistName) async throws
    func createPlaylist(named name: String, with item: Keepsake) async throws
}

/// One of Apple's most-played lists.
struct Favorites: Sendable {
    var name: String
    var albums: [Play] = []
    var songs: [Play] = []
}

/// One track that has been played at some point.
struct Play: Hashable, Sendable {
    var track: String
    var album: String
    var artist: String
}
