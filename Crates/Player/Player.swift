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
    /// The playing album's tracks.
    private(set) var tracks: [AlbumTrack] = []
    private(set) var isPlaying = false
    /// True from the tap until sound starts.
    private(set) var isStarting = false
    var problem: String?
    /// Hears about tracks that have really been listened to.
    @ObservationIgnored var onPlayed: ([Play]) -> Void = { _ in }

    @ObservationIgnored private let source: any AlbumSource
    @ObservationIgnored private var watchers = Set<AnyCancellable>()
    @ObservationIgnored private var request = 0
    /// Counts down to when the current track counts as played.
    @ObservationIgnored private var countdown: Task<Void, Never>?
    @ObservationIgnored private var counting: String?
    /// For a moment after a track starts, Apple's clock can still show the last one's time.
    @ObservationIgnored private var startedAt = Date.distantPast
    @ObservationIgnored private var lastSeen: (index: Int, at: Date)?
    /// Pretend time for the Simulator.
    private var sampleTime = 0.0
    private var sampleSince: Date?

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
        if self.album?.id != album.id { tracks = [] }
        self.album = album
        trackID = track?.id
        trackTitle = track?.title
        isStarting = true
        problem = nil
        lastSeen = nil
        defer { if mine == request { isStarting = false } }

        guard let live else {
            let all = (try? await source.tracks(of: album)) ?? []
            guard mine == request else { return }
            tracks = all
            pretend(at: all.firstIndex { $0.id == track?.id } ?? 0)
            isPlaying = true
            countPlay()
            return
        }

        // Quiet at once, so the old track doesn't play on under the new one's name.
        if ApplicationMusicPlayer.shared.state.playbackStatus == .playing { ApplicationMusicPlayer.shared.pause() }
        do {
            let full = try await live.fullAlbum(id: album.id)
            // A newer tap wins over one that was still loading.
            guard mine == request else { return }
            tracks = (try? await live.tracks(of: album)) ?? []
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
            guard mine == request else { return }
            let first = tracks.first { $0.id == track?.id } ?? tracks.first
            trackID = first?.id
            trackTitle = first?.title
            startedAt = .now
            isPlaying = true
            isStarting = false
            countPlay()
        } catch {
            guard mine == request else { return }
            isPlaying = false
            await explain(error)
        }
    }

    func togglePlayPause() async {
        guard live != nil else {
            sampleTime = elapsed
            isPlaying.toggle()
            sampleSince = isPlaying ? .now : nil
            countPlay()
            return
        }
        if isPlaying {
            ApplicationMusicPlayer.shared.pause()
        } else {
            do { try await ApplicationMusicPlayer.shared.play() } catch { await explain(error) }
        }
    }

    private func sync() {
        // While something new loads, Apple's player still describes the old track.
        guard !isStarting else { return }
        let player = ApplicationMusicPlayer.shared
        isPlaying = player.state.playbackStatus == .playing
        guard let entry = player.queue.currentEntry else { return }
        if case .song(let song)? = entry.item {
            let id = song.id.rawValue
            // Apple sometimes swaps in another copy of a track; its name still says which one it is.
            trackID = tracks.contains { $0.id == id } ? id : tracks.first { $0.title == song.title }?.id ?? id
            trackTitle = song.title
        }
        countPlay()
    }

    /// Picks up what changed while the app was in the background.
    func catchUp() {
        if live != nil, album != nil { sync() }
    }

    // MARK: Moving around

    var trackIndex: Int? { tracks.firstIndex { $0.id == trackID } }
    var duration: TimeInterval? { trackIndex.flatMap { tracks[$0].duration } }
    var hasNext: Bool { trackIndex.map { $0 + 1 < tracks.count } ?? false }

    /// Seconds into the track. It moves on its own, so screens ask for it as often as they need it.
    var elapsed: TimeInterval {
        if isStarting { return 0 }
        let clock = live != nil ? ApplicationMusicPlayer.shared.playbackTime : 0
        if live != nil, clock > 3, Date.now.timeIntervalSince(startedAt) < 1.5 { return 0 }
        let time = live != nil ? clock
            : sampleTime + (sampleSince.map { Date.now.timeIntervalSince($0) } ?? 0)
        return min(max(time, 0), duration ?? .infinity)
    }

    func seek(to time: TimeInterval) {
        startedAt = .distantPast
        if live != nil {
            ApplicationMusicPlayer.shared.playbackTime = time
        } else {
            sampleTime = time
            sampleSince = isPlaying ? .now : nil
        }
    }

    func next() async {
        guard hasNext, let trackIndex else { return }
        guard live != nil else { pretend(at: trackIndex + 1); countPlay(); return }
        do { try await ApplicationMusicPlayer.shared.skipToNextEntry() } catch { await explain(error) }
        startedAt = .now
        sync()
    }

    /// Goes to the start of the track, or to the one before if it only just began.
    func previous() async {
        guard elapsed <= 3, let trackIndex, trackIndex > 0 else { seek(to: 0); return }
        guard live != nil else { pretend(at: trackIndex - 1); countPlay(); return }
        do { try await ApplicationMusicPlayer.shared.skipToPreviousEntry() } catch { await explain(error) }
        startedAt = .now
        sync()
    }

    private func pretend(at index: Int) {
        guard tracks.indices.contains(index) else { return }
        trackID = tracks[index].id
        trackTitle = tracks[index].title
        sampleTime = 0
        sampleSince = .now
    }

    // MARK: Counting plays

    /// A track counts after 30 seconds, or halfway through a shorter one.
    private func countPlay() {
        guard let album, let index = trackIndex else { return }
        if let lastSeen, lastSeen.index != index {
            let played = PlayMath.playedThrough(tracks, from: lastSeen.index, to: index, in: Date.now.timeIntervalSince(lastSeen.at))
            report(played, on: album)
        }
        if lastSeen?.index != index { lastSeen = (index, .now) }

        guard isPlaying else {
            countdown?.cancel()
            counting = nil
            return
        }
        let track = tracks[index]
        guard counting != track.id else { return }
        countdown?.cancel()
        counting = track.id
        countdown = Task { [weak self] in
            try? await Task.sleep(for: .seconds(PlayMath.countsAfter(track)))
            guard !Task.isCancelled, let self, self.trackID == track.id, self.isPlaying else { return }
            self.report([track], on: album)
        }
    }

    private func report(_ tracks: [AlbumTrack], on album: CrateAlbum) {
        guard !tracks.isEmpty else { return }
        onPlayed(tracks.map { Play(track: $0.title, album: album.title, artist: album.artist) })
    }

    private func explain(_ error: Error) async {
        let subscription = try? await MusicSubscription.current
        problem = subscription?.canPlayCatalogContent == false
            ? "Playing albums needs an active Apple Music subscription."
            : "Couldn't play this album. \(error.localizedDescription)"
    }
}

/// The arithmetic of what counts as played, kept apart so it can be tested.
enum PlayMath {
    static func countsAfter(_ track: AlbumTrack) -> TimeInterval { min(30, (track.duration ?? 60) / 2) }

    /// With the screen off the app sleeps and wakes up tracks later. The ones in between count
    /// if enough time went by to have played them, and not if they were skipped.
    static func playedThrough(_ tracks: [AlbumTrack], from: Int, to: Int, in seconds: TimeInterval) -> [AlbumTrack] {
        guard from >= 0, from < to, to < tracks.count, seconds >= countsAfter(tracks[from]) else { return [] }
        let between = tracks[(from + 1)..<to]
        let needed = between.reduce(0) { $0 + ($1.duration ?? 180) }
        return seconds >= needed * 0.9 ? Array(tracks[from..<to]) : []
    }
}
