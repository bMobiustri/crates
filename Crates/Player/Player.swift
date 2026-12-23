import Combine
import Foundation
import MusicKit
import Observation

/// Plays albums through Apple Music and tells the screens what's on.
@MainActor
@Observable
final class Player {
    private(set) var album: CrateAlbum?
    private(set) var trackID: String?
    private(set) var trackTitle: String?
    private(set) var isPlaying = false
    /// True from the tap until sound starts.
    private(set) var isStarting = false
    var problem: String?

    @ObservationIgnored private let source: any AlbumSource
    @ObservationIgnored private var watchers = Set<AnyCancellable>()
    @ObservationIgnored private var request = 0

    private var live: AppleMusicSource? { source as? AppleMusicSource }

    init(source: any AlbumSource) {
        self.source = source
        guard source is AppleMusicSource else { return }
        let player = ApplicationMusicPlayer.shared
        player.state.objectWillChange
            .sink { [weak self] _ in Task { @MainActor in self?.sync() } }
            .store(in: &watchers)
        player.queue.objectWillChange
            .sink { [weak self] _ in Task { @MainActor in self?.sync() } }
            .store(in: &watchers)
    }

    /// Plays an album from the top, or from one of its tracks.
    func play(_ album: CrateAlbum, from track: AlbumTrack? = nil) async {
        request += 1
        let mine = request
        self.album = album
        trackID = track?.id
        trackTitle = track?.title
        isStarting = true
        problem = nil
        defer { if mine == request { isStarting = false } }

        guard let live else {
            let first = try? await source.tracks(of: album).first
            guard mine == request else { return }
            trackID = track?.id ?? first?.id
            trackTitle = track?.title ?? first?.title
            isPlaying = true
            return
        }

        do {
            let full = try await live.fullAlbum(id: album.id)
            // A newer tap wins over one that was still loading.
            guard mine == request else { return }
            let player = ApplicationMusicPlayer.shared
            if let track, let start = full.tracks?.first(where: { $0.id.rawValue == track.id }) {
                player.queue = ApplicationMusicPlayer.Queue(album: full, startingAt: start)
            } else {
                player.queue = [full]
            }
            do {
                try await player.play()
            } catch {
                // The first play after launch can fail while the system player wakes up.
                try await Task.sleep(for: .seconds(1))
                guard mine == request else { return }
                try await player.play()
            }
            sync()
        } catch {
            guard mine == request else { return }
            await explain(error)
        }
    }

    func togglePlayPause() async {
        guard live != nil else { isPlaying.toggle(); return }
        if isPlaying {
            ApplicationMusicPlayer.shared.pause()
        } else {
            do { try await ApplicationMusicPlayer.shared.play() } catch { await explain(error) }
        }
    }

    private func sync() {
        let player = ApplicationMusicPlayer.shared
        isPlaying = player.state.playbackStatus == .playing
        // While a new album loads, the queue still describes the old one.
        guard !isStarting || isPlaying, let entry = player.queue.currentEntry else { return }
        if case .song(let song)? = entry.item {
            trackID = song.id.rawValue
            trackTitle = song.title
        }
    }

    private func explain(_ error: Error) async {
        let subscription = try? await MusicSubscription.current
        problem = subscription?.canPlayCatalogContent == false
            ? "Playing albums needs an active Apple Music subscription."
            : "Couldn't play this album. \(error.localizedDescription)"
    }
}
