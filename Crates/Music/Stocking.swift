import Foundation

/// An album with its full release date, before it's sorted into crates.
struct PoolAlbum: Hashable, Sendable {
    var album: CrateAlbum
    /// Year-month-day, so plain text comparison puts dates in order.
    var released: String
    var isCompilation = false
    /// Apple's genres for it, such as "Grunge", "Alternative" and "Music".
    var genres: [String] = []
}

/// Everything Apple Music offers for the Floor, unsorted.
struct Pools: Sendable {
    struct Chart: Sendable { var genre: String; var albums: [PoolAlbum] }
    var charts: [Chart] = []
    /// Albums in the person's library, latest added first.
    var library: [PoolAlbum] = []
    /// Apple's personal recommendations.
    var picks: [PoolAlbum] = []
    /// Full albums by the artists most saved in the library.
    var yourArtists: [PoolAlbum] = []
}

enum Aisle: String, Codable, CaseIterable, Identifiable, Sendable {
    case new, throwback, year, genre, scenes, moods, activities, labels, picks, library

    var id: Self { self }

    var name: String {
        switch self {
        case .new: "New arrivals"
        case .throwback: "Throwback"
        case .year: "By year"
        case .genre: "By genre"
        case .scenes: "Scenes & Eras"
        case .moods: "Moods"
        case .activities: "Activities"
        case .labels: "Labels"
        case .picks: "Staff picks"
        case .library: "From your library"
        }
    }
}

struct Crate: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var detail: String
    var aisle: Aisle
    /// Groups crates on an aisle's page.
    var section: String?
    var albums: [CrateAlbum]
}

/// Sorts what Apple Music offers into crates. No network and no clock of its own, so it can be tested.
enum Stocking {
    static let smallestCrate = 4
    static let largestCrate = 200

    static func crates(from pools: Pools, now: Date = .now) -> [Crate] {
        let today = day(now)
        let released = { (a: PoolAlbum) in a.released <= today && !a.released.isEmpty }
        let charts = pools.charts.map { chart in
            Pools.Chart(genre: chart.genre, albums: chart.albums.filter { released($0) && !$0.isCompilation })
        }
        let library = pools.library.filter(released)
        let yourArtists = pools.yourArtists.filter { released($0) && !$0.isCompilation }
        let everyChart = interleaved(charts.map(\.albums))
        let owned = Set(library.map { sameAlbumKey($0.album) })
        let thisYear = Int(today.prefix(4)) ?? 0
        let newestFirst = { (a: PoolAlbum, b: PoolAlbum) in a.released > b.released }
        var crates: [Crate] = []

        func add(_ id: String, _ name: String, _ detail: String, _ aisle: Aisle, section: String? = nil,
                 atLeast minimum: Int = smallestCrate, _ albums: [PoolAlbum]) {
            let unique = withoutRepeats(albums.map(\.album))
            guard unique.count >= minimum else { return }
            crates.append(Crate(id: id, name: name, detail: detail, aisle: aisle, section: section,
                                albums: Array(unique.prefix(largestCrate))))
        }

        // New arrivals
        let halfYearAgo = day(now - 182 * 86_400), twoMonthsAgo = day(now - 61 * 86_400)
        add("new-your-artists", "New from your artists", "The last six months", .new, atLeast: 1,
            yourArtists.filter { $0.released >= halfYearAgo }.sorted(by: newestFirst))
        add("new-popular", "New and popular", "The last two months", .new,
            everyChart.filter { $0.released >= twoMonthsAgo }.sorted(by: newestFirst))
        for chart in charts {
            add("new-\(chart.genre)", "New \(chart.genre)", "The last six months", .new, section: "By genre",
                chart.albums.filter { $0.released >= halfYearAgo }.sorted(by: newestFirst))
        }

        // Throwback. The order changes daily, so there's a reason to come back.
        var shuffle = SeededRandom(seed: UInt64(max(0, now.timeIntervalSince1970 / 86_400)))
        add("rediscover", "Rediscover", "Saved albums over ten years old", .throwback,
            library.filter { $0.album.year <= thisYear - 10 }.shuffled(using: &shuffle))
        add("deeper", "Deeper cuts", "Older albums by your artists that you haven't saved", .throwback,
            yourArtists.filter { $0.album.year <= thisYear - 5 && !owned.contains(sameAlbumKey($0.album)) }
                .shuffled(using: &shuffle))
        add("still-spinning", "Still spinning", "Popular now, over 20 years old", .throwback,
            everyChart.filter { $0.album.year <= thisYear - 20 })

        // By year
        let dated = everyChart + yourArtists + library.filter { !$0.isCompilation }
        let byYear = Dictionary(grouping: dated, by: \.album.year)
        for decade in Set(byYear.keys.map { $0 / 10 * 10 }).sorted(by: >) where decade >= 1920 {
            add("decade-\(decade)", "The \(decade)s", "Every genre", .year, section: "Decades",
                dated.filter { $0.album.year / 10 * 10 == decade })
        }
        for year in byYear.keys.sorted(by: >) {
            add("year-\(year)", String(year), "Every genre", .year, section: "Years", atLeast: 10, byYear[year] ?? [])
        }

        // By genre, then by any narrower genre Apple files enough of these albums under
        let homes = narrowGenres(in: charts)
        for chart in charts {
            let before = crates.count
            add("genre-\(chart.genre)", chart.genre, "Most played now", .genre, section: chart.genre, atLeast: 10, chart.albums)
            guard crates.count > before else { continue }
            for genre in homes.keys.sorted() where homes[genre] == chart.genre {
                add("genre-\(chart.genre)-\(genre)", genre, "Most played now", .genre, section: chart.genre, atLeast: 10,
                    chart.albums.filter { $0.genres.contains(genre) })
            }
        }

        // From your library
        add("picked", "Picked for you", "Apple Music's suggestions, albums only", .library, pools.picks.filter(released))
        add("recently-added", "Recently added", "Latest first", .library, Array(library.prefix(60)))
        add("collection", "Your whole collection", "By artist", .library, library.sorted {
            ($0.album.artist.lowercased(), $0.released) < ($1.album.artist.lowercased(), $1.released)
        })
        return crates
    }

    /// Each narrow genre and the broad one it belongs under. An album on the Blues chart can also be tagged
    /// Folk, so a narrow genre goes where most of its albums say it belongs, not to the first chart it's on.
    static func narrowGenres(in charts: [Pools.Chart]) -> [String: String] {
        let broad = Dictionary(charts.map { (AlbumMatcher.normalize($0.genre), $0.genre) }) { first, _ in first }
        var seen = Set<String>()
        var votes: [String: [String: Int]] = [:]
        for album in charts.flatMap(\.albums) where seen.insert(album.album.id).inserted {
            let homes = album.genres.compactMap { broad[AlbumMatcher.normalize($0)] }
            for genre in album.genres where genre != "Music" && broad[AlbumMatcher.normalize(genre)] == nil {
                for home in homes { votes[genre, default: [:]][home, default: 0] += 1 }
            }
        }
        // Apple keeps folk beside singer-songwriters, but tags it with whatever chart it reaches.
        let known = ["folk": "singer songwriter", "contemporary folk": "singer songwriter", "traditional folk": "singer songwriter",
                     "alternative folk": "singer songwriter"]
        return Dictionary(uniqueKeysWithValues: votes.compactMap { genre, homes in
            if let home = known[AlbumMatcher.normalize(genre)] { return broad[home].map { (genre, $0) } }
            return homes.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { (genre, $0.key) }
        })
    }

    /// Up to eight crates for the front of the Floor: the personal ones, then a daily rotation.
    static func featured(from crates: [Crate], now: Date = .now) -> [Crate] {
        let first = ["new-your-artists", "picked", "rediscover"].compactMap { id in crates.first { $0.id == id } }
        var shuffle = SeededRandom(seed: UInt64(max(0, now.timeIntervalSince1970 / 86_400)))
        let rest = crates.filter { crate in crate.albums.count >= 12 && !first.contains { $0.id == crate.id } && crate.aisle != .library }
        return first + rest.shuffled(using: &shuffle).prefix(8 - first.count)
    }

    /// Turns Apple's answer into an album, or nothing for singles, EPs and albums that can't be played.
    static func album(from item: CatalogItem) -> PoolAlbum? {
        guard let a = item.attributes, a.playParams != nil, let released = a.releaseDate,
              let year = Int(released.prefix(4)),
              isFullAlbum(title: a.name, isSingle: a.isSingle ?? false, tracks: a.trackCount ?? 0) else { return nil }
        // Some old albums carry only a year.
        let padded = released.count == 4 ? released + "-01-01" : released.count == 7 ? released + "-01" : released
        return PoolAlbum(album: CrateAlbum(id: item.id, title: a.name, artist: a.artistName, year: year,
                                           artwork: a.artwork?.url, color: a.artwork?.bgColor,
                                           tracks: a.trackCount),
                         released: padded, isCompilation: a.isCompilation ?? false, genres: a.genreNames ?? [])
    }

    /// Four tracks is enough: "A Love Supreme" has four.
    static func isFullAlbum(title: String, isSingle: Bool, tracks: Int) -> Bool {
        let words = AlbumMatcher.normalize(title).split(separator: " ")
        return !isSingle && tracks >= 4 && !(words.count > 1 && ["ep", "single"].contains(words.last))
    }

    /// One copy of each album: deluxe, remastered and clean versions count as the same one.
    static func withoutRepeats(_ albums: [CrateAlbum]) -> [CrateAlbum] {
        var seen = Set<String>()
        return albums.filter { seen.insert(sameAlbumKey($0)).inserted }
    }

    static func sameAlbumKey(_ album: CrateAlbum) -> String {
        AlbumMatcher.normalize(AlbumMatcher.withoutBrackets(album.title)) + "|" + AlbumMatcher.normalize(album.artist)
    }

    /// First of each list, then second of each, so no genre crowds the front.
    static func interleaved(_ lists: [[PoolAlbum]]) -> [PoolAlbum] {
        (0..<(lists.map(\.count).max() ?? 0)).flatMap { i in lists.compactMap { i < $0.count ? $0[i] : nil } }
    }

    static func day(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day())
    }
}
