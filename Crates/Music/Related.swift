import Foundation
import MediaPlayer
import MusicKit

/// What Keep digging and Unheard only ask Apple Music for.
extension AppleMusicSource {
    func related(to album: CrateAlbum) async throws -> [PoolAlbum] {
        let listed = try await view("/v1/catalog/{storefront}/albums/\(album.id)/view/related-albums")
        if !listed.isEmpty { return listed }
        // Not every album has related ones. Similar artists' albums are the next best thing.
        let page = try await api.get("/v1/catalog/{storefront}/albums/\(album.id)", as: CatalogPage.self)
        guard let artist = page.data.first?.relationships?.artists?.data.first?.id else { return [] }
        let similar: CatalogItem.References
        do {
            similar = try await api.get("/v1/catalog/{storefront}/artists/\(artist)/view/similar-artists")
        } catch let error as MusicDataRequest.Error where error.status == 404 {
            return []
        }
        let lists = await concurrently(Array(similar.data.prefix(6)), limit: 3) { [self] other in
            (try? await view("/v1/catalog/{storefront}/artists/\(other.id)/view/full-albums")) ?? []
        }
        return Stocking.interleaved(lists)
    }

    /// Apple answers "not found" for a list that's merely empty.
    private func view(_ path: String) async throws -> [PoolAlbum] {
        do {
            return try await api.get(path, as: CatalogPage.self).data.compactMap(Stocking.album)
        } catch let error as MusicDataRequest.Error where error.status == 404 {
            return []
        }
    }

    func recentPlays() async -> [Play] {
        var plays: [Play] = []
        var page = await api.tryGet("/v1/me/recent/played/tracks", ["types": "songs,library-songs", "limit": "30"], as: PlayedPayload.self)
        for turn in 0..<5 {
            guard let list = page else { break }
            plays += list.data.compactMap { item in
                guard let a = item.attributes, let album = a.albumName else { return nil }
                return Play(track: a.name, album: album, artist: a.artistName)
            }
            guard turn < 4, let next = list.next else { break }
            page = await api.tryGet(next, next.contains("types=") ? [:] : ["types": "songs,library-songs"], as: PlayedPayload.self)
        }
        return plays
    }

    /// MusicKit's own play counts are often missing, so this asks the older Media Player library.
    func libraryPlays() async -> [Play] {
        await Task.detached(priority: .utility) {
            (MPMediaQuery.songs().items ?? []).compactMap { item in
                guard item.playCount > 0, let track = item.title, let album = item.albumTitle,
                      let artist = item.albumArtist ?? item.artist else { return nil }
                return Play(track: track, album: album, artist: artist)
            }
        }.value
    }
}

struct PlayedPayload: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        struct Attributes: Decodable, Sendable { var name: String; var artistName: String; var albumName: String? }
        var attributes: Attributes?
    }
    var data: [Item]
    var next: String?
}
