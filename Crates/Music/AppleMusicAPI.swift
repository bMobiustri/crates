import Foundation
import MusicKit

/// Raw requests to Apple Music, for the lists MusicKit has no ready-made request for.
actor AppleMusicAPI {
    private var storefront: String?

    /// Fetches a path such as "/v1/me/recommendations". "{storefront}" becomes the person's country.
    func get<T: Decodable & Sendable>(_ path: String, _ query: [String: String] = [:], as type: T.Type = T.self) async throws -> T {
        var path = path
        if path.contains("{storefront}") { path = path.replacingOccurrences(of: "{storefront}", with: try await country()) }
        // Apple's "next" links arrive with their own query, which has to survive.
        guard var components = URLComponents(string: "https://api.music.apple.com" + path) else { throw URLError(.badURL) }
        if !query.isEmpty {
            components.queryItems = (components.queryItems ?? []) + query.sorted { $0.key < $1.key }.map(URLQueryItem.init)
        }
        guard let url = components.url else { throw URLError(.badURL) }
        let response = try await MusicDataRequest(urlRequest: URLRequest(url: url)).response()
        return try JSONDecoder().decode(T.self, from: response.data)
    }

    /// Background lists get one quiet retry, then go without.
    func tryGet<T: Decodable & Sendable>(_ path: String, _ query: [String: String] = [:], as type: T.Type = T.self) async -> T? {
        if let reply = try? await get(path, query, as: type) { return reply }
        try? await Task.sleep(for: .seconds(1))
        return try? await get(path, query, as: type)
    }

    private func country() async throws -> String {
        if let storefront { return storefront }
        let code = try await MusicDataRequest.currentCountryCode
        storefront = code
        return code
    }
}

/// An album as Apple Music's web service describes it. Only the fields Crates uses.
struct CatalogItem: Decodable, Sendable {
    struct Attributes: Decodable, Sendable {
        var name: String
        var artistName: String
        var releaseDate: String?
        var trackCount: Int?
        var isSingle: Bool?
        var isCompilation: Bool?
        var contentRating: String?
        var artwork: Artwork?
        var playParams: PlayParams?
        var genreNames: [String]?
    }
    struct Artwork: Decodable, Sendable {
        var url: String
        var bgColor: String?
    }
    struct PlayParams: Decodable, Sendable { var id: String }
    struct Relationships: Decodable, Sendable { var artists: References? }
    struct References: Decodable, Sendable { var data: [Reference] }
    struct Reference: Decodable, Sendable { var id: String }

    var id: String
    /// "albums", "playlists" and so on. Mixed lists need it.
    var type: String?
    var attributes: Attributes?
    var relationships: Relationships?
}

struct CatalogPage: Decodable, Sendable {
    var data: [CatalogItem]
    var next: String?
}

struct SearchPayload: Decodable, Sendable {
    struct Results: Decodable, Sendable { var albums: CatalogPage? }
    var results: Results

    /// Albums that can be played; ones Apple only lists are left out.
    var candidates: [CatalogCandidate] {
        (results.albums?.data ?? []).compactMap { item in
            guard let a = item.attributes, a.playParams != nil else { return nil }
            return CatalogCandidate(
                id: item.id, title: a.name, artist: a.artistName,
                year: a.releaseDate.flatMap { Int($0.prefix(4)) }, trackCount: a.trackCount ?? 0,
                isSingle: a.isSingle ?? false, isExplicit: a.contentRating == "explicit",
                isClean: a.contentRating == "clean", artwork: a.artwork?.url, color: a.artwork?.bgColor)
        }
    }
}

struct ChartPayload: Decodable, Sendable {
    struct Results: Decodable, Sendable { var albums: [CatalogPage]? }
    var results: Results
}

struct GenrePayload: Decodable, Sendable {
    struct Genre: Decodable, Sendable {
        struct Attributes: Decodable, Sendable { var name: String; var parentId: String? }
        var id: String
        var attributes: Attributes?
    }
    var data: [Genre]
}

struct RecommendationPayload: Decodable, Sendable {
    struct Recommendation: Decodable, Sendable {
        struct Relationships: Decodable, Sendable { var contents: Contents? }
        var relationships: Relationships?
    }
    /// Mixed albums, playlists and stations. Anything unreadable as an album is skipped.
    struct Contents: Decodable, Sendable {
        var albums: [CatalogItem]
        private enum Key: CodingKey { case data }
        private struct Lenient: Decodable { var item: CatalogItem?
            init(from decoder: Decoder) throws { item = try? CatalogItem(from: decoder) }
        }
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Key.self)
            albums = try box.decodeIfPresent([Lenient].self, forKey: .data)?
                .compactMap(\.item).filter { $0.type == "albums" } ?? []
        }
    }
    var data: [Recommendation]
}

struct LibraryPayload: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        struct Attributes: Decodable, Sendable { var dateAdded: String? }
        struct Relationships: Decodable, Sendable { var catalog: CatalogPage? }
        var attributes: Attributes?
        var relationships: Relationships?
    }
    var data: [Item]
    var next: String?
}
