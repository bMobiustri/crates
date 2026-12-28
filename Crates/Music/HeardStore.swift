import Foundation
import Observation

/// Which tracks of which albums have been played. An album is heard once more than half its tracks have.
struct HeardRecord: Codable, Equatable, Sendable {
    /// Album name, then artist, then track names. Artists stay separate because a track's artist
    /// can read "OutKast feat. Raekwon" on an album by OutKast.
    private(set) var plays: [String: [String: Set<String>]] = [:]
    /// Albums marked by hand, which beats counting.
    private(set) var marks: [String: Bool] = [:]

    mutating func add(_ list: [Play]) {
        for play in list {
            plays[Self.key(play.album), default: [:]][AlbumMatcher.normalize(play.artist), default: []].insert(Self.key(play.track))
        }
    }

    mutating func mark(_ album: CrateAlbum, heard: Bool) {
        marks[Stocking.sameAlbumKey(album)] = heard
    }

    func isHeard(_ album: CrateAlbum) -> Bool {
        if !marks.isEmpty, let mark = marks[Stocking.sameAlbumKey(album)] { return mark }
        guard let total = album.tracks, total > 0, let byArtist = plays[Self.key(album.title)] else { return false }
        let artist = AlbumMatcher.normalize(album.artist)
        let heard = byArtist
            .filter { AlbumMatcher.containsWords($0.key, artist) || AlbumMatcher.containsWords(artist, $0.key) }
            .reduce(into: Set<String>()) { $0.formUnion($1.value) }
        return Double(heard.count) / Double(total) > 0.5
    }

    /// "Rosa Parks (feat. Raekwon)" and "Rosa Parks" are the same track; so are editions of an album.
    private static func key(_ name: String) -> String { AlbumMatcher.normalize(AlbumMatcher.withoutBrackets(name)) }
}

/// Keeps the record on the phone and tops it up from Apple Music.
@MainActor
@Observable
final class HeardStore {
    private(set) var record = HeardRecord()
    /// True once Apple Music's plays have been added since the app opened.
    private(set) var isUpToDate = false

    @ObservationIgnored private let source: any AlbumSource
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var libraryRead = Date.distantPast
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(source: any AlbumSource, remembers: Bool) {
        self.source = source
        file = remembers ? URL.applicationSupportDirectory.appending(path: "Crates/heard.json") : nil
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(HeardRecord.self, from: data) { record = saved }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        add(await source.recentPlays())
        if Date.now.timeIntervalSince(libraryRead) > 6 * 60 * 60 {
            let plays = await source.libraryPlays()
            // A big library takes a while to compare, so that happens off the main thread.
            let fromLibrary = await Task.detached { var record = HeardRecord(); record.add(plays); return record }.value
            libraryRead = .now
            change { $0.merge(fromLibrary) }
        }
        isUpToDate = true
    }

    func add(_ plays: [Play]) { change { $0.add(plays) } }

    func mark(_ album: CrateAlbum, heard: Bool) { change { $0.mark(album, heard: heard) } }

    private func change(_ edit: (inout HeardRecord) -> Void) {
        var next = record
        edit(&next)
        guard next != record else { return }
        record = next
        save()
    }

    private func save() {
        guard let file else { return }
        let record = record, last = saving
        saving = Task.detached(priority: .utility) {
            await last?.value // One at a time, so an older copy never lands last.
            guard let data = try? JSONEncoder().encode(record) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }
}

extension HeardRecord {
    mutating func merge(_ other: HeardRecord) {
        for (album, artists) in other.plays {
            plays[album, default: [:]].merge(artists) { $0.union($1) }
        }
        marks.merge(other.marks) { mine, _ in mine }
    }
}
