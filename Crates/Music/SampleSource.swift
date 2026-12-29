import Foundation

/// Stand-in albums for the Simulator: real names from the recipe, drawn covers, made-up tracks.
struct SampleSource: AlbumSource {
    func album(for recipe: RecipeAlbum) async throws -> CrateAlbum? {
        CrateAlbum(id: recipe.key, title: recipe.title, artist: recipe.artist, year: recipe.year,
                   artwork: nil, color: nil, tracks: 12)
    }

    func tracks(of album: CrateAlbum) async throws -> [AlbumTrack] {
        (1...12).map {
            AlbumTrack(id: "\(album.id)#\($0)", title: "Sample track \($0)", disc: 1, number: $0,
                       duration: TimeInterval(150 + $0 * 11))
        }
    }

    func related(to album: CrateAlbum) async throws -> [PoolAlbum] {
        try await Task.sleep(for: .milliseconds(300))
        return (1...6).map { i in
            PoolAlbum(album: CrateAlbum(id: "\(album.id)>\(i)", title: "Goes with \(album.title.prefix(20)) \(i)",
                                        artist: "\(album.artist) friend \(i)", year: album.year, artwork: nil, color: nil, tracks: 12),
                      released: "\(album.year)-01-01")
        }
    }

    /// Two Atlanta albums count as heard, so Unheard only has something to hide.
    func recentPlays() async -> [Play] {
        ["Soul Food|Goodie Mob", "ATLiens|OutKast"].map { $0.components(separatedBy: "|") }.flatMap { names in
            (1...9).map { Play(track: "Sample track \($0)", album: names[0], artist: names[1]) }
        }
    }

    func libraryPlays() async -> [Play] { [] }
    func isInLibrary(_ album: CrateAlbum) async -> Bool { false }
    func save(_ item: Keepsake) async throws { try await Task.sleep(for: .milliseconds(300)) }
    func playlists() async throws -> [PlaylistName] { ["Sunday drive", "Kitchen", "For Sam"].map { PlaylistName(id: $0, name: $0) } }
    func add(_ item: Keepsake, to playlist: PlaylistName) async throws { try await Task.sleep(for: .milliseconds(300)) }
    func createPlaylist(named name: String, with item: Keepsake) async throws {}
    func favorites() async -> [Favorites] {
        [Favorites(name: "Heavy rotation", albums: [Play(track: "", album: "Aquemini", artist: "OutKast")])]
    }
    func sleeveNotes(of album: CrateAlbum) async -> SleeveNotes { SleeveNotes(label: "Sample Records", released: String(album.year)) }

    func pools(partial: @Sendable (Pools) async -> Void) async -> Pools {
        func made(_ kind: String, _ count: Int, _ years: ClosedRange<Int>) -> [PoolAlbum] {
            (0..<count).map { i in
                let year = years.lowerBound + (i * 7) % years.count
                return PoolAlbum(album: CrateAlbum(id: "\(kind)-\(i)", title: "\(kind) sample \(i + 1)",
                                                   artist: "Sample artist \(i % 23 + 1)", year: year, artwork: nil, color: nil, tracks: 12),
                                 released: "\(year)-01-01")
            }
        }
        let thisYear = Calendar.current.component(.year, from: .now)
        let recent = made("New", 24, thisYear...thisYear).map {
            PoolAlbum(album: $0.album, released: Stocking.day(.now - 86_400 * 9))
        }
        return Pools(
            charts: ["Hip-Hop/Rap", "Jazz", "Rock", "R&B/Soul", "Electronic"].map {
                .init(genre: $0, albums: made($0, 120, 1962...(thisYear - 1)))
            } + [.init(genre: "Pop", albums: recent)],
            library: made("Library", 60, 1970...(thisYear - 1)), picks: made("Picked", 20, 1990...(thisYear - 1)),
            yourArtists: recent + made("Catalog", 80, 1975...(thisYear - 1)))
    }
}
