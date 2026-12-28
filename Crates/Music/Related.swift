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
            plays += list.plays
            guard turn < 4, let next = list.next else { break }
            page = await api.tryGet(next, next.contains("types=") ? [:] : ["types": "songs,library-songs"], as: PlayedPayload.self)
        }
        return plays
    }

    /// MusicKit's own play counts are often missing, so this asks the older Media Player library.
    func libraryPlays() async -> [Play] {
        await Task.detached(priority: .utility) {
            (MPMediaQuery.songs().items ?? []).compactMap { item in
                guard item.playCount > 0 || item.lastPlayedDate != nil, let track = item.title, let album = item.albumTitle,
                      let artist = item.albumArtist ?? item.artist else { return nil }
                return Play(track: track, album: album, artist: artist)
            }
        }.value
    }
}

extension AppleMusicSource {
    func favorites() async -> [Favorites] {
        async let rotation = heavyRotation()
        async let replays = replays()
        return await [Favorites(name: "Heavy rotation", albums: rotation)] + replays
    }

    private func heavyRotation() async -> [Play] {
        var albums: [Play] = []
        var page = await api.tryGet("/v1/me/history/heavy-rotation", as: MixedPage.self)
        for turn in 0..<5 {
            guard let list = page else { break }
            albums += list.albums
            guard turn < 4, let next = list.next else { break }
            page = await api.tryGet(next, as: MixedPage.self)
        }
        return albums
    }

    /// The most played albums and songs of every Replay year Apple will share. Its documentation only promises
    /// the latest one. Older years are asked for by name, and it's fine if Apple has none.
    private func replays() async -> [Favorites] {
        let views = ["views": "top-albums,top-songs"]
        let latest = await api.tryGet("/v1/me/music-summaries", views.merging(["filter[year]": "latest"]) { $1 }, as: ReplayPayload.self)
        guard let latest, let id = latest.data.first?.id else { return [Favorites(name: "Replay")] }
        guard let digits = id.range(of: "20[0-9]{2}", options: .regularExpression), let year = Int(id[digits]) else {
            return [await favorites(named: "Replay", from: latest)]
        }
        let api = api
        let older = Array((2015..<max(year, 2016)).reversed())
        let past = await concurrently(older, limit: 3) { past in
            let name = id.replacingCharacters(in: digits, with: String(past))
            return (past, try? await api.get("/v1/me/music-summaries/\(name)", views, as: ReplayPayload.self))
        }
        var lists = [await favorites(named: "Replay \(year)", from: latest)]
        for (year, reply) in past {
            guard let reply else { continue }
            lists.append(await favorites(named: "Replay \(year)", from: reply))
        }
        return lists
    }

    private func favorites(named name: String, from replay: ReplayPayload) async -> Favorites {
        var list = Favorites(name: name)
        let albums = replay.ids(in: "top-albums", of: "album").prefix(100), songs = replay.ids(in: "top-songs", of: "song").prefix(300)
        if !albums.isEmpty {
            list.albums = await api.tryGet("/v1/catalog/{storefront}/albums", ["ids": albums.joined(separator: ",")], as: MixedPage.self)?.albums ?? []
        }
        if !songs.isEmpty {
            list.songs = await api.tryGet("/v1/catalog/{storefront}/songs", ["ids": songs.joined(separator: ",")], as: PlayedPayload.self)?.plays ?? []
        }
        return list
    }

    func sleeveNotes(of album: CrateAlbum) async -> SleeveNotes {
        guard let found = await api.tryGet("/v1/catalog/{storefront}/albums/\(album.id)", as: SleevePayload.self)?.data.first else { return SleeveNotes() }
        var seen = Set<String>()
        let writers = (found.relationships?.tracks?.data ?? []).compactMap(\.attributes?.composerName)
            .flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ",&")) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        return SleeveNotes(label: found.attributes?.recordLabel, released: found.attributes?.releaseDate.map(Self.readable),
                           copyright: found.attributes?.copyright, writers: writers)
    }

    /// "1996-08-27" as the phone writes dates. Dates without a day stay as they are.
    private static func readable(_ day: String) -> String {
        guard let date = try? Date(day, strategy: .iso8601.year().month().day()) else { return day }
        return date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt))
    }
}

/// A list with albums among other things. Only names are read, so library and catalog albums both work.
struct MixedPage: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        struct Attributes: Decodable, Sendable { var name: String?; var artistName: String? }
        var type: String?
        var attributes: Attributes?
    }
    var data: [Item]
    var next: String?

    var albums: [Play] {
        data.compactMap { item in
            guard item.type == "albums" || item.type == "library-albums",
                  let name = item.attributes?.name, let artist = item.attributes?.artistName else { return nil }
            return Play(track: "", album: name, artist: artist)
        }
    }
}

struct ReplayPayload: Decodable, Sendable {
    struct Summary: Decodable, Sendable { var id: String?; var views: [String: View]? }
    struct View: Decodable, Sendable { var data: [Entry]? }
    struct Entry: Decodable, Sendable { var relationships: [String: CatalogItem.References]? }
    var data: [Summary]

    /// Catalog IDs are all digits. Library ones aren't, and can't be looked up in the catalog.
    func ids(in view: String, of kind: String) -> [String] {
        let entries: [Entry] = data.flatMap { $0.views?[view]?.data ?? [] }
        let ids: [String] = entries.flatMap { entry -> [String] in
            let items = entry.relationships?[kind] ?? entry.relationships?[kind + "s"]
            return (items?.data ?? []).map(\.id)
        }
        return ids.filter { $0.allSatisfy(\.isNumber) }
    }
}

struct SleevePayload: Decodable, Sendable {
    struct Album: Decodable, Sendable {
        struct Attributes: Decodable, Sendable { var recordLabel: String?; var releaseDate: String?; var copyright: String? }
        struct Relationships: Decodable, Sendable { var tracks: Tracks? }
        var attributes: Attributes?
        var relationships: Relationships?
    }
    struct Tracks: Decodable, Sendable { var data: [Track] }
    struct Track: Decodable, Sendable {
        struct Attributes: Decodable, Sendable { var composerName: String? }
        var attributes: Attributes?
    }
    var data: [Album]
}

struct PlayedPayload: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        struct Attributes: Decodable, Sendable { var name: String; var artistName: String; var albumName: String? }
        var attributes: Attributes?
    }
    var data: [Item]
    var next: String?

    var plays: [Play] {
        data.compactMap { item in
            guard let a = item.attributes, let album = a.albumName else { return nil }
            return Play(track: a.name, album: album, artist: a.artistName)
        }
    }
}
