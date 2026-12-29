import Foundation
import MusicKit

/// The live Apple Music catalog.
actor AppleMusicSource: AlbumSource {
    private var loaded: [String: Album] = [:]
    private var loading: [String: Task<Album, Error>] = [:]
    let api = AppleMusicAPI()
    /// Playlists by ID, from the last time they were listed.
    var myPlaylists: [String: Playlist] = [:]

    func album(for recipe: RecipeAlbum) async throws -> CrateAlbum? {
        // Apple's search sometimes trips over an artist's name, so a miss gets a second try by title.
        var match = AlbumMatcher.best(for: recipe, in: try await search("\(recipe.artist) \(recipe.title)"))
        if match == nil {
            match = AlbumMatcher.best(for: recipe, in: try await search(AlbumMatcher.withoutBrackets(recipe.title)))
        }
        guard let match else { return nil }
        // The recipe's year is the original release; Apple's can be a reissue's.
        return CrateAlbum(id: match.id, title: match.title, artist: match.artist, year: recipe.year,
                          artwork: match.artwork, color: match.color, tracks: match.trackCount)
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
        try await api.get("/v1/catalog/{storefront}/search",
                          ["types": "albums", "limit": "15", "term": term], as: SearchPayload.self).candidates
    }
}

enum SourceError: LocalizedError {
    case albumUnavailable, songUnavailable, playlistUnavailable, syncIsOff

    var errorDescription: String? {
        switch self {
        case .albumUnavailable: "This album isn't available on Apple Music right now."
        case .songUnavailable: "This song isn't available on Apple Music right now."
        case .playlistUnavailable: "That playlist isn't in your library any more."
        case .syncIsOff: "Turn on Sync Library for Music in the Settings app, then try again."
        }
    }
}
