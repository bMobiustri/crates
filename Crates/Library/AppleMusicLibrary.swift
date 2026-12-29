import Foundation
import MusicKit

/// Writing to the person's own library. Only ever done when they ask for it.
extension AppleMusicSource {
    func isInLibrary(_ album: CrateAlbum) async -> Bool {
        let reply = try? await api.get("/v1/catalog/{storefront}/albums/\(album.id)", ["relate": "library"], as: InLibraryPayload.self)
        return reply?.isInLibrary ?? false
    }

    func save(_ item: Keepsake) async throws {
        try await explaining {
            switch item {
            case .album(let album):
                try await MusicLibrary.shared.add(fullAlbum(id: album.id))
            case .song(let track, let album):
                switch try await self.track(track, on: album) {
                case .song(let song): try await MusicLibrary.shared.add(song)
                case .musicVideo(let video): try await MusicLibrary.shared.add(video)
                @unknown default: throw SourceError.songUnavailable
                }
            }
        }
    }

    /// Your own playlists, latest first. Ones Apple or someone else made can't be added to.
    func playlists() async throws -> [PlaylistName] {
        let all = try await MusicLibraryRequest<Playlist>().response().items
        let yours = all.filter { playlist in
            switch playlist.kind {
            case .editorial, .external, .personalMix, .replay: false
            default: true
            }
        }
        let sorted = yours.sorted { ($0.lastModifiedDate ?? .distantPast, $1.name) > ($1.lastModifiedDate ?? .distantPast, $0.name) }
        myPlaylists = Dictionary(sorted.map { ($0.id.rawValue, $0) }) { first, _ in first }
        return sorted.map { PlaylistName(id: $0.id.rawValue, name: $0.name) }
    }

    func add(_ item: Keepsake, to playlist: PlaylistName) async throws {
        guard let target = myPlaylists[playlist.id] else { throw SourceError.playlistUnavailable }
        try await explaining {
            switch item {
            case .album(let album):
                _ = try await MusicLibrary.shared.add(fullAlbum(id: album.id), to: target)
            case .song(let track, let album):
                _ = try await MusicLibrary.shared.add(self.track(track, on: album), to: target)
            }
        }
    }

    func createPlaylist(named name: String, with item: Keepsake) async throws {
        try await explaining {
            switch item {
            case .album(let album):
                let items = [try await fullAlbum(id: album.id)]
                _ = try await MusicLibrary.shared.createPlaylist(name: name, description: nil, authorDisplayName: nil, items: items)
            case .song(let track, let album):
                let items = [try await self.track(track, on: album)]
                _ = try await MusicLibrary.shared.createPlaylist(name: name, description: nil, authorDisplayName: nil, items: items)
            }
        }
    }

    private func track(_ track: AlbumTrack, on album: CrateAlbum) async throws -> Track {
        guard let found = try await fullAlbum(id: album.id).tracks?.first(where: { $0.id.rawValue == track.id }) else {
            throw SourceError.songUnavailable
        }
        return found
    }

    /// Apple's own message is vague when Sync Library is off, which is the usual reason saving fails.
    private func explaining(_ work: () async throws -> Void) async throws {
        do { try await work() } catch {
            if let subscription = try? await MusicSubscription.current, !subscription.hasCloudLibraryEnabled {
                throw SourceError.syncIsOff
            }
            throw error
        }
    }
}

struct InLibraryPayload: Decodable, Sendable {
    struct Album: Decodable, Sendable {
        struct Relationships: Decodable, Sendable { var library: CatalogItem.References? }
        var relationships: Relationships?
    }
    var data: [Album]

    var isInLibrary: Bool { !(data.first?.relationships?.library?.data.isEmpty ?? true) }
}
