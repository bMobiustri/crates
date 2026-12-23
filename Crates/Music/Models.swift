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
    let name: String
    let detail: String
    let albums: [RecipeAlbum]

    static let atlantaHipHop = bundled("atlanta-hip-hop")

    static func bundled(_ name: String) -> CrateRecipe {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let recipe = try? JSONDecoder().decode(CrateRecipe.self, from: data)
        else { fatalError("Missing or unreadable crate recipe: \(name)") }
        return recipe
    }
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
}
