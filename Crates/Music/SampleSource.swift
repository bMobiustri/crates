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
}
