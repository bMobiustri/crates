import Foundation
import Observation

/// An album or one of its songs, on its way to your library or a playlist.
enum Keepsake: Identifiable, Hashable, Sendable {
    case album(CrateAlbum)
    case song(AlbumTrack, on: CrateAlbum)

    var id: String {
        switch self {
        case .album(let album): "album-" + album.id
        case .song(let track, let album): "song-" + album.id + "-" + track.id
        }
    }

    var title: String {
        switch self {
        case .album(let album): album.title
        case .song(let track, _): track.title
        }
    }

    var album: CrateAlbum {
        switch self {
        case .album(let album), .song(_, let album): album
        }
    }
}

/// One of your playlists, as the list of them shows it.
struct PlaylistName: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

/// Saves albums and songs to your Apple Music library and playlists.
@MainActor
@Observable
final class Keeper {
    /// A line that shows for a moment, such as "Saved to your library".
    private(set) var notice: String?
    /// What you're choosing a playlist for.
    var choosing: Keepsake?
    /// Albums known to be in your library.
    private(set) var saved: Set<String> = []
    private(set) var isBusy = false

    @ObservationIgnored private let source: any AlbumSource
    @ObservationIgnored private var fading: Task<Void, Never>?

    init(source: any AlbumSource) { self.source = source }

    func check(_ album: CrateAlbum) async {
        guard !saved.contains(album.id), await source.isInLibrary(album) else { return }
        saved.insert(album.id)
    }

    func save(_ item: Keepsake) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await source.save(item)
            if case .album(let album) = item { saved.insert(album.id) }
            say("Saved \(item.title) to your library")
        } catch {
            say("Couldn't save it. \(error.localizedDescription)")
        }
    }

    func playlists() async throws -> [PlaylistName] { try await source.playlists() }

    /// Says what went wrong, or nothing when it worked.
    func add(_ item: Keepsake, to playlist: PlaylistName) async -> String? {
        await put(item, in: playlist.name) { try await $0.add(item, to: playlist) }
    }

    func add(_ item: Keepsake, toNewPlaylist name: String) async -> String? {
        await put(item, in: name) { try await $0.createPlaylist(named: name, with: item) }
    }

    private func put(_ item: Keepsake, in name: String, _ work: (any AlbumSource) async throws -> Void) async -> String? {
        // One at a time: a second tap would add everything twice.
        guard !isBusy else { return nil }
        isBusy = true
        defer { isBusy = false }
        do {
            try await work(source)
            choosing = nil
            say("Added \(item.title) to \(name)")
            return nil
        } catch {
            return "Couldn't add to \(name). \(error.localizedDescription)"
        }
    }

    private func say(_ text: String) {
        notice = text
        fading?.cancel()
        fading = Task {
            try? await Task.sleep(for: .seconds(text.count > 60 ? 6 : 3))
            if !Task.isCancelled { notice = nil }
        }
    }
}
