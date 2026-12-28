import Foundation

/// The back of the sleeve: who made the record.
struct Credits: Codable, Equatable, Sendable {
    struct Person: Codable, Equatable, Sendable {
        var name: String
        /// "guitar, vocals". Empty when the heading already says it.
        var roles: String
        /// "tracks 2, 5". Empty for the whole album.
        var tracks: String
    }
    struct Section: Codable, Equatable, Sendable { var title: String; var people: [Person] }
    var sections: [Section] = []
}

/// What Apple Music says about an album. Apple shares songwriters with other apps, but not producers or players.
struct SleeveNotes: Codable, Equatable, Sendable {
    var label: String?
    var released: String?
    var copyright: String?
    /// Songwriters, one entry per track.
    var writers: [String] = []
}

/// Credits from MusicBrainz, the open music encyclopedia. Only the album's name and artist are sent there.
actor CreditsStore {
    static let shared = CreditsStore()

    private var known: [String: Credits] = [:]
    private var nextSlot = Date.distantPast
    private let folder = URL.cachesDirectory.appending(path: "Credits")

    /// Nil means MusicBrainz doesn't have the album. Throws when it can't be reached.
    func credits(for album: CrateAlbum) async throws -> Credits? {
        if let credits = known[album.id] { return credits }
        let file = folder.appending(path: (album.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "album") + ".json")
        if let data = try? Data(contentsOf: file), let credits = try? JSONDecoder().decode(Credits.self, from: data) {
            known[album.id] = credits
            return credits
        }
        let title = AlbumMatcher.withoutBrackets(album.title).filter { $0 != "\"" && $0 != "\\" }
        let artist = album.artist.filter { $0 != "\"" && $0 != "\\" }
        let found: MBSearch = try await get("release", [
            "query": "release:\"\(title)\" AND artist:\"\(artist)\"", "limit": "50",
        ])
        var best: Credits?
        // Editions differ in how carefully they were filled in, so try a few and keep the fullest.
        for release in found.candidates(for: album).prefix(3) {
            let full: MBRelease
            do {
                full = try await get("release/\(release.id)", [
                    "inc": "recordings+artist-rels+recording-level-rels+work-rels+work-level-rels",
                ])
            } catch {
                // What one edition had is better than nothing.
                if best == nil { throw error }
                break
            }
            let credits = full.credits
            if credits.count > (best?.count ?? 0) { best = credits }
            if credits.sections.count >= 3 || credits.count >= 8 { break }
        }
        guard let best else { return nil }
        known[album.id] = best
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(best).write(to: file, options: .atomic)
        return best
    }

    /// MusicBrainz allows one request a second. It's often too busy and says to try again in a second, so this does.
    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        var components = URLComponents(string: "https://musicbrainz.org/ws/2/" + path)!
        components.queryItems = query.sorted { $0.key < $1.key }.map(URLQueryItem.init) + [URLQueryItem(name: "fmt", value: "json")]
        // "+" separates words in "inc", but in a title it has to be spelled out. URLComponents leaves it alone.
        if query["inc"] == nil {
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var request = URLRequest(url: components.url!)
        request.setValue("Crates/1.0 (iOS app)", forHTTPHeaderField: "User-Agent")
        for attempt in 0..<12 {
            let slot = max(nextSlot, .now)
            nextSlot = slot + 1.1
            try await Task.sleep(for: .seconds(max(0, slot.timeIntervalSinceNow)))
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return try JSONDecoder().decode(T.self, from: data) }
            guard status == 503, attempt < 11 else { break }
        }
        throw URLError(.badServerResponse)
    }
}

// MARK: MusicBrainz's answers

struct MBSearch: Decodable, Sendable {
    struct Artist: Decodable, Sendable { var name: String }
    struct Group: Decodable, Sendable {
        var type: String?
        enum CodingKeys: String, CodingKey { case type = "primary-type" }
    }
    struct Release: Decodable, Sendable {
        var id: String
        var title: String
        var status: String?
        var date: String?
        var trackCount: Int?
        var artists: [Artist]?
        var disambiguation: String?
        var group: Group?
        enum CodingKeys: String, CodingKey {
            case id, title, status, date, disambiguation, group = "release-group", trackCount = "track-count", artists = "artist-credit"
        }
    }
    var releases: [Release]

    /// Releases that are this album: the closest track count first, then the oldest.
    func candidates(for album: CrateAlbum) -> [Release] {
        let title = AlbumMatcher.normalize(AlbumMatcher.withoutBrackets(album.title)), artist = AlbumMatcher.normalize(album.artist)
        return releases.filter { release in
            let names = (release.artists ?? []).map { AlbumMatcher.normalize($0.name) }
            return AlbumMatcher.normalize(AlbumMatcher.withoutBrackets(release.title)) == title
                && names.contains { AlbumMatcher.containsWords($0, artist) || AlbumMatcher.containsWords(artist, $0) }
                && release.status != "Bootleg" && (release.group?.type ?? "Album") == "Album"
                && !(release.disambiguation ?? "").localizedCaseInsensitiveContains("instrumental")
        }
        .sorted { a, b in
            func distance(_ r: Release) -> Int { abs((r.trackCount ?? 0) - (album.tracks ?? r.trackCount ?? 0)) }
            return (distance(a), a.date ?? "9999") < (distance(b), b.date ?? "9999")
        }
    }
}

struct MBRelease: Decodable, Sendable {
    struct Named: Decodable, Sendable { var name: String }
    struct Relation: Decodable, Sendable {
        var type: String
        var attributes: [String]?
        var artist: Named?
        var work: Work?
    }
    struct Work: Decodable, Sendable { var relations: [Relation]? }
    struct Recording: Decodable, Sendable { var relations: [Relation]? }
    struct Track: Decodable, Sendable { var position: Int?; var recording: Recording? }
    struct Medium: Decodable, Sendable { var tracks: [Track]? }

    var relations: [Relation]?
    var media: [Medium]?
}

extension Credits {
    var count: Int { sections.reduce(0) { $0 + $1.people.count } }
}

extension MBRelease {
    private static let headings = ["Produced by", "Performed by", "Written by", "Recorded and mixed by", "Artwork"]

    /// Which heading a credit goes under, and what to call it there.
    private static func place(_ relation: Relation) -> (heading: Int, role: String)? {
        let extras = (relation.attributes ?? []).filter { !["additional", "guest", "solo", "minor"].contains($0) }
        let extra = extras.joined(separator: ", ")
        switch relation.type {
        case "producer": return (0, extra.isEmpty ? "" : extra + " producer")
        case "instrument": return (1, extra.isEmpty ? "instruments" : extra)
        case "vocal": return (1, extra.isEmpty ? "vocals" : extra)
        case "performer": return (1, "")
        case "programming", "conductor": return (1, relation.type)
        case "performing orchestra": return (1, "orchestra")
        case "composer", "writer": return (2, "")
        case "lyricist": return (2, "lyrics")
        case "arranger", "instrument arranger", "vocal arranger", "orchestrator": return (2, "arranger")
        case "engineer", "sound", "audio": return (3, extra.isEmpty ? "engineer" : extra + " engineer")
        case "recording": return (3, "recording")
        case "mix": return (3, "mix")
        case "mastering": return (3, "mastering")
        case "remixer": return (3, "remix")
        case "photography", "illustration", "art direction", "design", "graphic design": return (4, relation.type)
        case "design/illustration", "artwork": return (4, "design")
        default: return nil
        }
    }

    var credits: Credits {
        struct Tally { var roles: [String] = []; var tracks = Set<Int>(); var isWholeAlbum = false }
        var tallies = Self.headings.map { _ in [String: Tally]() }
        var order = Self.headings.map { _ in [String]() }

        func add(_ relation: Relation, track: Int?) {
            guard let name = relation.artist?.name, let (heading, role) = Self.place(relation) else { return }
            if tallies[heading][name] == nil { order[heading].append(name) }
            var tally = tallies[heading][name] ?? Tally()
            if !role.isEmpty, !tally.roles.contains(role) { tally.roles.append(role) }
            if let track { tally.tracks.insert(track) } else { tally.isWholeAlbum = true }
            tallies[heading][name] = tally
        }

        for relation in relations ?? [] { add(relation, track: nil) }
        let discs = (media ?? []).filter { !($0.tracks ?? []).isEmpty }
        var number = 0
        for disc in discs {
            for track in disc.tracks ?? [] {
                number += 1
                for relation in track.recording?.relations ?? [] {
                    add(relation, track: number)
                    for written in relation.work?.relations ?? [] { add(written, track: number) }
                }
            }
        }

        var credits = Credits()
        for (heading, title) in Self.headings.enumerated() where !order[heading].isEmpty {
            let people = order[heading].enumerated().map { place, name in (place: place, name: name, tally: tallies[heading][name]!) }
                .sorted {
                    let a = $0.tally.isWholeAlbum ? Int.max : $0.tally.tracks.count, b = $1.tally.isWholeAlbum ? Int.max : $1.tally.tracks.count
                    return a != b ? a > b : $0.place < $1.place
                }
                .map { entry in
                    let on = entry.tally.tracks.sorted()
                    let tracks = entry.tally.isWholeAlbum || on.count == number ? ""
                        // Numbers restart on every disc, so they'd mislead there.
                        : on.count > 4 || discs.count > 1 ? "\(on.count) \(on.count == 1 ? "track" : "tracks")"
                        : (on.count == 1 ? "track " : "tracks ") + on.map(String.init).joined(separator: ", ")
                    return Credits.Person(name: entry.name, roles: entry.tally.roles.joined(separator: ", "), tracks: tracks)
                }
            credits.sections.append(.init(title: title, people: people))
        }
        return credits
    }
}
