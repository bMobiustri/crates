import Foundation
import MusicKit
import Observation

/// The app's single connection to Apple Music: permission, subscription, and playback.
@MainActor
@Observable
final class MusicSession {
    var authStatus: MusicAuthorization.Status = MusicAuthorization.currentStatus
    var canPlayCatalog = false
    var album: Album?
    var message: String?
    var isWorking = false

    /// Asks for Apple Music permission (shows the system prompt the first time).
    func connect() async {
        authStatus = await MusicAuthorization.request()
        await refresh()
    }

    /// Checks the subscription and loads the test album.
    func refresh() async {
        guard authStatus == .authorized else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let subscription = try await MusicSubscription.current
            canPlayCatalog = subscription.canPlayCatalogContent
            if album == nil {
                album = try await findAlbum(matching: "OutKast ATLiens")
            }
            message = nil
        } catch {
            message = "Couldn't reach Apple Music: \(error.localizedDescription)"
        }
    }

    /// Searches the Apple Music catalog and returns the first full album (not a single).
    func findAlbum(matching term: String) async throws -> Album? {
        var request = MusicCatalogSearchRequest(term: term, types: [Album.self])
        request.limit = 5
        let response = try await request.response()
        return response.albums.first(where: { $0.isSingle != true }) ?? response.albums.first
    }

    func play(_ album: Album) async {
        do {
            let player = ApplicationMusicPlayer.shared
            player.queue = [album]
            try await player.play()
            message = nil
        } catch {
            message = "Couldn't start playback: \(error.localizedDescription)"
        }
    }

    func pause() {
        ApplicationMusicPlayer.shared.pause()
    }

    func resume() async {
        do {
            try await ApplicationMusicPlayer.shared.play()
        } catch {
            message = "Couldn't resume playback: \(error.localizedDescription)"
        }
    }
}
