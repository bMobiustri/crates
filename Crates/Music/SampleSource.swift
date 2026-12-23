import Foundation

/// Stand-in albums for the Simulator: real names from the recipe, drawn covers, made-up tracks.
struct SampleSource: AlbumSource {
    func album(for recipe: RecipeAlbum) async throws -> CrateAlbum? {
        CrateAlbum(id: recipe.key, title: recipe.title, artist: recipe.artist, year: recipe.year,
                   artwork: nil, color: nil)
    }

    func tracks(of album: CrateAlbum) async throws -> [AlbumTrack] {
        (1...12).map {
            AlbumTrack(id: "\(album.id)#\($0)", title: "Sample track \($0)", disc: 1, number: $0,
                       duration: TimeInterval(150 + $0 * 11))
        }
    }

    func pools(partial: @Sendable (Pools) async -> Void) async -> Pools {
        func made(_ kind: String, _ count: Int, _ years: ClosedRange<Int>) -> [PoolAlbum] {
            (0..<count).map { i in
                let year = years.lowerBound + (i * 7) % years.count
                return PoolAlbum(album: CrateAlbum(id: "\(kind)-\(i)", title: "\(kind) sample \(i + 1)",
                                                   artist: "Sample artist \(i % 23 + 1)", year: year, artwork: nil, color: nil),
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
