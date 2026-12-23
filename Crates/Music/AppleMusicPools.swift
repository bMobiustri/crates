import Foundation

/// Gathers the Floor's raw material. Each list is optional: if one fails, the others still fill crates.
extension AppleMusicSource {
    func pools(partial: @Sendable (Pools) async -> Void) async -> Pools {
        async let library = libraryAlbums()
        async let picks = recommendations()
        var pools = Pools()
        pools.charts = await charts()
        await partial(pools)
        pools.library = await library
        pools.picks = await picks
        await partial(pools)
        pools.yourArtists = await catalogs(ofArtistsIn: pools.library)
        return pools
    }

    private static let notMusic: Set<String> = [
        "comedy", "spoken word", "fitness and workout", "karaoke", "childrens music", "disney",
    ]

    private func charts() async -> [Pools.Chart] {
        guard let genres = await api.tryGet("/v1/catalog/{storefront}/genres", ["limit": "100"], as: GenrePayload.self) else { return [] }
        // 34 is "Music", the parent of every genre.
        let wanted = genres.data.filter { genre in
            guard let a = genre.attributes, genre.id != "34" else { return false }
            return (a.parentId == nil || a.parentId == "34") && !Self.notMusic.contains(AlbumMatcher.normalize(a.name))
        }
        let api = api
        return await concurrently(wanted, limit: 6) { genre in
            var albums: [PoolAlbum] = []
            var page = await api.tryGet("/v1/catalog/{storefront}/charts",
                                        ["types": "albums", "genre": genre.id, "limit": "50"], as: ChartPayload.self)
            for turn in 0..<4 {
                guard let list = page?.results.albums?.first else { break }
                albums += list.data.compactMap(Stocking.album)
                guard turn < 3, let next = list.next else { break }
                page = await api.tryGet(next, as: ChartPayload.self)
            }
            return Pools.Chart(genre: genre.attributes?.name ?? "", albums: albums)
        }
    }

    private func recommendations() async -> [PoolAlbum] {
        let reply = await api.tryGet("/v1/me/recommendations", ["limit": "30"], as: RecommendationPayload.self)
        return Stocking.interleaved((reply?.data ?? []).map {
            ($0.relationships?.contents?.albums ?? []).compactMap(Stocking.album)
        })
    }

    private func libraryAlbums() async -> [PoolAlbum] {
        var found: [(added: String, album: PoolAlbum)] = []
        var page = await api.tryGet("/v1/me/library/albums", ["include": "catalog", "limit": "100"], as: LibraryPayload.self)
        for _ in 0..<30 {
            guard let list = page else { break }
            found += list.data.compactMap { item in
                item.relationships?.catalog?.data.first.flatMap(Stocking.album).map { (item.attributes?.dateAdded ?? "", $0) }
            }
            guard let next = list.next else { break }
            // Apple's link leaves out what was asked for, so ask again unless it's there.
            page = await api.tryGet(next, next.contains("include=") ? [:] : ["include": "catalog", "limit": "100"], as: LibraryPayload.self)
        }
        return found.sorted { $0.added > $1.added }.map(\.album)
    }

    /// Every full album by the 60 artists with the most albums in the library.
    private func catalogs(ofArtistsIn library: [PoolAlbum]) async -> [PoolAlbum] {
        let byArtist = Dictionary(grouping: library.filter { AlbumMatcher.normalize($0.album.artist) != "various artists" },
                                  by: \.album.artist)
        let oneAlbumEach = byArtist.values
            .sorted { ($0.count, $1[0].album.artist) > ($1.count, $0[0].album.artist) }
            .prefix(60).map { $0[0].album.id }
        let batches = stride(from: 0, to: oneAlbumEach.count, by: 20).map { Array(oneAlbumEach[$0..<min($0 + 20, oneAlbumEach.count)]) }
        let api = api
        let artistIDs = await concurrently(batches, limit: 3) { ids in
            await api.tryGet("/v1/catalog/{storefront}/albums", ["ids": ids.joined(separator: ",")], as: CatalogPage.self)?
                .data.compactMap { $0.relationships?.artists?.data.first?.id } ?? []
        }
        var seen = Set<String>()
        let artists = artistIDs.flatMap { $0 }.filter { seen.insert($0).inserted }
        let catalogs = await concurrently(artists, limit: 6) { id in
            await api.tryGet("/v1/catalog/{storefront}/artists/\(id)/view/full-albums", ["limit": "100"], as: CatalogPage.self)?
                .data.compactMap(Stocking.album) ?? []
        }
        return Stocking.interleaved(catalogs)
    }
}

/// Runs work a few at a time and returns results in the original order.
func concurrently<Item: Sendable, Result: Sendable>(
    _ items: [Item], limit: Int, _ work: @escaping @Sendable (Item) async -> Result
) async -> [Result] {
    await withTaskGroup(of: (Int, Result).self) { group in
        var waiting = items.enumerated().makeIterator()
        for _ in 0..<limit {
            guard let (i, item) = waiting.next() else { break }
            group.addTask { (i, await work(item)) }
        }
        var results = [Result?](repeating: nil, count: items.count)
        while let (i, result) = await group.next() {
            results[i] = result
            if let (j, item) = waiting.next() { group.addTask { (j, await work(item)) } }
        }
        return results.compactMap { $0 }
    }
}
