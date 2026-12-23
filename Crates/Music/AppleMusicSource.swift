import Foundation
import MusicKit

/// The live Apple Music catalog.
actor AppleMusicSource: AlbumSource {
    private var loaded: [String: Album] = [:]
    private var loading: [String: Task<Album, Error>] = [:]
    private var storefront: String?

    func album(for recipe: RecipeAlbum) async throws -> CrateAlbum? {
        // Apple's search sometimes trips over an artist's name, so a miss gets a second try by title.
        var match = AlbumMatcher.best(for: recipe, in: try await search("\(recipe.artist) \(recipe.title)"))
        if match == nil {
            match = AlbumMatcher.best(for: recipe, in: try await search(AlbumMatcher.withoutBrackets(recipe.title)))
        }
        guard let match else { return nil }
        // The recipe's year is the original release; Apple's can be a reissue's.
        return CrateAlbum(id: match.id, title: match.title, artist: match.artist, year: recipe.year,
                          artwork: match.artwork, color: match.color)
    }

    func tracks(of album: CrateAlbum) async throws -> [AlbumTrack] {
        let full = try await fullAlbum(id: album.id)
        return (full.tracks ?? []).enumerated().map { index, track in
            AlbumTrack(id: track.id.rawValue, title: track.title, disc: track.discNumber ?? 1,
                       number: track.trackNumber ?? index + 1, duration: track.duration)
        }
    }

    /// The album with its tracks, ready to hand to the player. Kept once loaded, so Play is quick.
    func fullAlbum(id: String) async throws -> Album {
        if let album = loaded[id] { return album }
        if let task = loading[id] { return try await task.value }
        let task = Task<Album, Error> {
            var request = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: MusicItemID(id))
            request.properties = [.tracks]
            guard let album = try await request.response().items.first else { throw SourceError.albumUnavailable }
            return album
        }
        loading[id] = task
        defer { loading[id] = nil }
        let album = try await task.value
        loaded[id] = album
        return album
    }

    private func search(_ term: String) async throws -> [CatalogCandidate] {
        let country: String
        if let storefront {
            country = storefront
        } else {
            country = try await MusicDataRequest.currentCountryCode
            storefront = country
        }
        var components = URLComponents(string: "https://api.music.apple.com/v1/catalog/\(country)/search")!
        components.queryItems = [
            URLQueryItem(name: "types", value: "albums"),
            URLQueryItem(name: "limit", value: "15"),
            URLQueryItem(name: "term", value: term),
        ]
        let response = try await MusicDataRequest(urlRequest: URLRequest(url: components.url!)).response()
        return try SearchPayload.candidates(from: response.data)
    }
}

enum SourceError: LocalizedError {
    case albumUnavailable

    var errorDescription: String? { "This album isn't available on Apple Music right now." }
}

/// The parts of Apple's search response that Crates uses.
struct SearchPayload: Decodable {
    struct Results: Decodable { var albums: Page? }
    struct Page: Decodable { var data: [Item] }
    struct Item: Decodable {
        var id: String
        var attributes: Attributes?
    }
    struct Attributes: Decodable {
        var name: String
        var artistName: String
        var releaseDate: String?
        var trackCount: Int?
        var isSingle: Bool?
        var contentRating: String?
        var artwork: Artwork?
        var playParams: PlayParams?
    }
    struct Artwork: Decodable {
        var url: String
        var bgColor: String?
    }
    struct PlayParams: Decodable { var id: String }

    var results: Results

    /// Albums that can be played; ones Apple only lists are left out.
    static func candidates(from data: Data) throws -> [CatalogCandidate] {
        let payload = try JSONDecoder().decode(SearchPayload.self, from: data)
        return (payload.results.albums?.data ?? []).compactMap { item in
            guard let a = item.attributes, a.playParams != nil else { return nil }
            return CatalogCandidate(
                id: item.id, title: a.name, artist: a.artistName,
                year: a.releaseDate.flatMap { Int($0.prefix(4)) }, trackCount: a.trackCount ?? 0,
                isSingle: a.isSingle ?? false, isExplicit: a.contentRating == "explicit",
                isClean: a.contentRating == "clean", artwork: a.artwork?.url, color: a.artwork?.bgColor)
        }
    }
}
