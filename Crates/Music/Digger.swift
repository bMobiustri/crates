import Foundation
import Observation

/// The part of a crate past its end: albums related to the ones already in it, found as you get there.
@MainActor
@Observable
final class Digger {
    private(set) var found: [CrateAlbum] = []
    private(set) var isDigging = false
    /// Nothing related is left.
    private(set) var reachedEnd = false
    private(set) var couldNotReach = false

    @ObservationIgnored private var trail = DigTrail()
    @ObservationIgnored private var restUntil = Date.distantPast
    @ObservationIgnored private let source: any AlbumSource
    private static let albumsPerDig = 8
    private static let roundsPerDig = 4

    init(source: any AlbumSource) { self.source = source }

    /// Finds the next few albums. Safe to call often: it does nothing while busy, finished or resting after a failure.
    func dig(from crate: [CrateAlbum], heard: HeardRecord, isRetry: Bool = false) async {
        guard !isDigging, !reachedEnd, !crate.isEmpty, isRetry || Date.now >= restUntil else { return }
        isDigging = true
        couldNotReach = false
        defer { isDigging = false }

        let before = found.count
        for _ in 0..<Self.roundsPerDig where found.count - before < Self.albumsPerDig {
            // Comparing names takes a moment, so it happens off the main thread.
            let start = trail
            let (ready, seeds) = await Task.detached {
                var trail = start
                trail.add(crate)
                let seeds = trail.nextSeeds()
                return (trail, seeds)
            }.value
            guard !seeds.isEmpty else { reachedEnd = found.count == before; return }

            let source = source
            let replies = await concurrently(seeds, limit: DigTrail.seedsPerRound) { try? await source.related(to: $0) }
            let lists = replies.compactMap { $0 }
            guard !lists.isEmpty else {
                // The seeds stay unused, so the next try starts from the same albums.
                couldNotReach = true
                restUntil = .now + 20
                return
            }
            let (next, picks) = await Task.detached {
                var trail = ready
                let picks = trail.pick(from: lists, heard: heard)
                return (trail, picks)
            }.value
            trail = next
            found += picks
        }
        if found.count == before { reachedEnd = true }
    }
}

/// Decides where to dig and what to keep. No network, so it can be tested.
struct DigTrail: Sendable {
    static let seedsPerRound = 4
    static let perArtist = 4

    private var crateSeeds: [CrateAlbum] = []
    private var foundSeeds: [CrateAlbum] = []
    private var knownIDs = Set<String>()
    private var knownKeys = Set<String>()
    private var artistCounts: [String: Int] = [:]
    private var years: ClosedRange<Int>?
    /// Crates about a period stay near it. This loosens when good finds run short.
    private var slack = 0

    /// Takes in the crate's own albums, including any that arrived since last time.
    mutating func add(_ crate: [CrateAlbum]) {
        let new = crate.filter { knownIDs.insert($0.id).inserted }
        guard !new.isEmpty else { return }
        for album in new { knownKeys.insert(Stocking.sameAlbumKey(album)) }
        // Mixed up, so the digging doesn't lean on whatever happens to come first.
        var shuffle = SeededRandom(seed: UInt64(new.count))
        crateSeeds += new.shuffled(using: &shuffle)
        let all = crate.map(\.year)
        if let low = all.min(), let high = all.max() { years = high - low <= 20 ? low...high : nil }
    }

    /// The crate's own albums lead first, because finds of finds drift off theme.
    mutating func nextSeeds() -> [CrateAlbum] {
        let fromCrate = Array(crateSeeds.prefix(Self.seedsPerRound))
        crateSeeds.removeFirst(fromCrate.count)
        let fromFound = Array(foundSeeds.prefix(Self.seedsPerRound - fromCrate.count))
        foundSeeds.removeFirst(fromFound.count)
        return fromCrate + fromFound
    }

    /// New albums from the suggestions, one list per seed: most suggested first, unheard before heard.
    mutating func pick(from lists: [[PoolAlbum]], heard: HeardRecord) -> [CrateAlbum] {
        var votes: [String: Int] = [:]
        var order: [(key: String, album: CrateAlbum)] = []
        for item in Stocking.interleaved(lists) where !item.isCompilation {
            if let years, !(years.lowerBound - slack...years.upperBound + slack).contains(item.album.year) { continue }
            let key = Stocking.sameAlbumKey(item.album)
            guard !knownKeys.contains(key) else { continue }
            if votes[key] == nil { order.append((key, item.album)) }
            votes[key, default: 0] += 1
        }
        let ranked = order.enumerated().map { place, item in
            (place: place, key: item.key, album: item.album, votes: votes[item.key] ?? 0, isHeard: heard.isHeard(item.album))
        }.sorted {
            if $0.isHeard != $1.isHeard { return !$0.isHeard }
            return $0.votes != $1.votes ? $0.votes > $1.votes : $0.place < $1.place
        }
        var picks: [CrateAlbum] = []
        for item in ranked {
            let artist = AlbumMatcher.normalize(item.album.artist)
            guard artistCounts[artist, default: 0] < Self.perArtist, knownIDs.insert(item.album.id).inserted else { continue }
            artistCounts[artist, default: 0] += 1
            knownKeys.insert(item.key)
            picks.append(item.album)
        }
        if picks.count < 4 { slack += 3 }
        foundSeeds += picks
        return picks
    }
}
