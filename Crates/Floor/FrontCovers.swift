import Foundation
import Observation

/// Picks the cover at the front of each bin, so no two crates look alike.
struct FrontCovers {
    /// Crate ID to the ID of the album in front.
    private(set) var leads: [String: String]
    private var names: [String: String] = [:]

    init(leads: [String: String] = [:]) { self.leads = leads }

    /// Crates keep the front they have while it's still theirs. The rest take their first album nobody
    /// else shows, small crates before large ones because they have less to choose from.
    mutating func assign(_ crates: [(id: String, albums: [CrateAlbum])]) {
        var next: [String: String] = [:]
        var taken = Set<String>()
        var waiting: [(id: String, albums: [CrateAlbum])] = []
        for crate in crates where !crate.albums.isEmpty {
            if let lead = leads[crate.id], let album = crate.albums.first(where: { $0.id == lead }),
               taken.insert(name(album)).inserted {
                next[crate.id] = lead
            } else {
                waiting.append(crate)
            }
        }
        for crate in waiting.sorted(by: { $0.albums.count < $1.albums.count }) {
            let free = crate.albums.first { !taken.contains(name($0)) }
            guard let album = free ?? crate.albums.first else { continue }
            taken.insert(name(album))
            next[crate.id] = album.id
        }
        leads = next
    }

    /// The covers a bin shows, front one first.
    func preview(_ id: String, _ albums: [CrateAlbum]) -> [CrateAlbum] {
        guard let lead = leads[id], let front = albums.first(where: { $0.id == lead }) else { return Array(albums.prefix(4)) }
        return [front] + albums.lazy.filter { $0.id != lead }.prefix(3)
    }

    /// Editions of one album share a cover, so they count as the same.
    private mutating func name(_ album: CrateAlbum) -> String {
        if let name = names[album.id] { return name }
        let name = Stocking.sameAlbumKey(album)
        names[album.id] = name
        return name
    }
}
