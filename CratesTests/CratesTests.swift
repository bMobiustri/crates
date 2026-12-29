import Foundation
import Testing
@testable import Crates

private func candidate(_ title: String, _ artist: String, year: Int = 1996, tracks: Int = 15) -> CatalogCandidate {
    CatalogCandidate(id: title + artist, title: title, artist: artist, year: year, trackCount: tracks)
}

struct AlbumMatcherTests {
    let atliens = RecipeAlbum(artist: "OutKast", title: "ATLiens", year: 1996)

    @Test func picksTheAlbumOverSinglesAndCovers() {
        var single = candidate("ATLiens", "Outkast", tracks: 8)
        single.isSingle = true
        let match = AlbumMatcher.best(for: atliens, in: [
            single, candidate("ATLiens (Instrumentals)", "Outkast"), candidate("ATLiens", "Some Tribute Band"),
            candidate("ATLiens", "Outkast"),
        ])
        #expect(match?.title == "ATLiens" && match?.artist == "Outkast" && match?.trackCount == 15)
    }

    @Test func prefersTheOriginalAndNeverGuesses() {
        let deluxe = candidate("ATLiens (25th Anniversary Deluxe Edition)", "Outkast", year: 2021, tracks: 29)
        #expect(AlbumMatcher.best(for: atliens, in: [deluxe, candidate("ATLiens", "Outkast")])?.title == "ATLiens")
        #expect(AlbumMatcher.best(for: atliens, in: [deluxe])?.trackCount == 29)
        #expect(AlbumMatcher.best(for: atliens, in: [candidate("Aquemini", "Outkast")]) == nil)
    }

    @Test func prefersExplicitOverClean() {
        var clean = candidate("ATLiens", "Outkast"); clean.isClean = true; clean.id = "clean"
        var explicit = candidate("ATLiens", "Outkast"); explicit.isExplicit = true; explicit.id = "explicit"
        #expect(AlbumMatcher.best(for: atliens, in: [clean, explicit])?.id == "explicit")
    }

    @Test func acceptsATitledCleanEditionOnlyAsAFallback() {
        let clean = candidate("ATLiens - Clean", "Outkast")
        #expect(AlbumMatcher.best(for: atliens, in: [clean])?.title == "ATLiens - Clean")
        #expect(AlbumMatcher.best(for: atliens, in: [clean, candidate("ATLiens", "Outkast")])?.title == "ATLiens")
    }

    @Test func seesThroughSpellingDifferences() {
        let jeezy = RecipeAlbum(artist: "Young Jeezy", title: "Let's Get It: Thug Motivation 101", year: 2005, aliases: ["Jeezy"])
        #expect(AlbumMatcher.best(for: jeezy, in: [candidate("Let’s Get It: Thug Motivation 101", "Jeezy")]) != nil)
        let usa = RecipeAlbum(artist: "Ying Yang Twins", title: "U.S.A. (United State of Atlanta)", year: 2005)
        #expect(AlbumMatcher.best(for: usa, in: [candidate("U.S.A. Still United", "Ying Yang Twins")]) == nil)
        #expect(AlbumMatcher.normalize("Cee-Lo & T.I.") == "cee lo and ti")
        #expect(AlbumMatcher.normalize("Destination...Out!") == AlbumMatcher.normalize("Destination... Out!"))
    }
}

private let atlanta = CrateRecipe.all.first { $0.id == "atlanta-hip-hop" }!

struct RecipeTests {
    @Test func everyRecipeIsWellFormed() {
        #expect(CrateRecipe.all.count == 135)
        #expect(Set(CrateRecipe.all.map(\.id)).count == 135 && Set(CrateRecipe.all.map(\.order)).count == 135)
        #expect(CrateRecipe.all.allSatisfy { $0.aisle != nil || $0.genre != nil })
        #expect(CrateRecipe.all.allSatisfy { ($0.aisle == .scenes) == RecipeShelf.scenes.contains($0.section ?? "") })
        for recipe in CrateRecipe.all {
            #expect(recipe.albums.count >= 15, "\(recipe.id)")
            #expect(Set(recipe.albums.map(\.key)).count == recipe.albums.count, "\(recipe.id)")
            // A detail such as "1994–2006" is a promise.
            let years = recipe.detail.split(separator: "–").compactMap { Int($0) }
            if years.count == 2 {
                #expect(recipe.albums.allSatisfy { (years[0]...years[1]).contains($0.year) }, "\(recipe.id)")
            }
        }
    }

    @Test func acceptsShortAlbumsButNotSingles() {
        let zombie = RecipeAlbum(artist: "Fela Kuti", title: "Zombie", year: 1976)
        #expect(AlbumMatcher.best(for: zombie, in: [candidate("Zombie", "Fela Kuti", year: 1976, tracks: 2)]) != nil)
        #expect(AlbumMatcher.best(for: zombie, in: [candidate("Zombie", "Fela Kuti", year: 1976, tracks: 1)]) == nil)
        #expect(AlbumMatcher.best(for: zombie, in: [candidate("Zombie - EP", "Fela Kuti", year: 1976, tracks: 2)]) != nil)
        #expect(AlbumMatcher.best(for: zombie, in: [candidate("Zombie", "Fela Kuti", tracks: 2), candidate("Zombie", "Fela Kuti", tracks: 7)])?.trackCount == 7)
    }

    @Test func readsAppleSearchAndSkipsUnplayable() throws {
        let json = """
        {"results":{"albums":{"data":[
        {"id":"1","attributes":{"name":"A","artistName":"B","releaseDate":"1996-08-27","trackCount":15,"isSingle":false,
        "contentRating":"explicit","artwork":{"url":"https://x/{w}x{h}.jpg","bgColor":"112233"},"playParams":{"id":"1"}}},
        {"id":"2","attributes":{"name":"C","artistName":"D"}}]}}}
        """
        let found = try JSONDecoder().decode(SearchPayload.self, from: Data(json.utf8)).candidates
        #expect(found.count == 1 && found[0].year == 1996 && found[0].isExplicit)
        #expect(CoverStore.address(found[0].artwork, size: .wall)?.absoluteString == "https://x/600x600.jpg")
        #expect(try JSONDecoder().decode(SearchPayload.self, from: Data(#"{"results":{}}"#.utf8)).candidates.isEmpty)
    }
}

/// Fails some lookups and lacks others, like a bad connection and an incomplete catalog.
private struct PatchySource: AlbumSource {
    func album(for recipe: RecipeAlbum) async throws -> CrateAlbum? {
        if recipe.year == 1998 { return nil }
        if recipe.year == 2003 { throw URLError(.timedOut) }
        return CrateAlbum(id: recipe.key, title: recipe.title, artist: recipe.artist, year: recipe.year, artwork: nil, color: nil)
    }
    func tracks(of album: CrateAlbum) async throws -> [AlbumTrack] { [] }
    func pools(partial: @Sendable (Pools) async -> Void) async -> Pools { Pools() }
    func related(to album: CrateAlbum) async throws -> [PoolAlbum] { throw URLError(.notConnectedToInternet) }
    func recentPlays() async -> [Play] { [] }
    func libraryPlays() async -> [Play] { [] }
    func favorites() async -> [Favorites] { [] }
    func sleeveNotes(of album: CrateAlbum) async -> SleeveNotes { SleeveNotes() }
    func isInLibrary(_ album: CrateAlbum) async -> Bool { false }
    func save(_ item: Keepsake) async throws { throw SourceError.syncIsOff }
    func playlists() async throws -> [PlaylistName] { [] }
    func add(_ item: Keepsake, to playlist: PlaylistName) async throws { throw URLError(.timedOut) }
    func createPlaylist(named name: String, with item: Keepsake) async throws {}
}

@MainActor
struct KeeperTests {
    private let album = CrateAlbum(id: "1", title: "ATLiens", artist: "OutKast", year: 1996, artwork: nil, color: nil)

    @Test func savesAnAlbumAndSaysSo() async {
        let keeper = Keeper(source: SampleSource())
        await keeper.save(.album(album))
        #expect(keeper.saved == ["1"] && keeper.notice == "Saved ATLiens to your library" && !keeper.isBusy)
    }

    @Test func explainsWhatWentWrong() async {
        let keeper = Keeper(source: PatchySource())
        await keeper.save(.album(album))
        #expect(keeper.saved.isEmpty && keeper.notice?.contains("Sync Library") == true)
        keeper.choosing = .album(album)
        // The list stays open when adding fails, and closes when it works.
        #expect(await keeper.add(.album(album), to: PlaylistName(id: "a", name: "Kitchen"))?.hasPrefix("Couldn't add to Kitchen") == true)
        #expect(keeper.choosing != nil)
        #expect(await keeper.add(.album(album), toNewPlaylist: "New") == nil)
        #expect(keeper.choosing == nil && keeper.notice == "Added ATLiens to New")
    }

    @Test func readsWhetherAnAlbumIsInTheLibrary() throws {
        func read(_ json: String) throws -> Bool { try JSONDecoder().decode(InLibraryPayload.self, from: Data(json.utf8)).isInLibrary }
        #expect(try read(#"{"data":[{"id":"1","relationships":{"library":{"data":[{"id":"l.x","type":"library-albums"}]}}}]}"#))
        #expect(try !read(#"{"data":[{"id":"1","relationships":{"library":{"data":[]}}}]}"#))
        #expect(try !read(#"{"data":[{"id":"1"}]}"#))
    }
}

@MainActor
struct CrateStoreTests {
    @Test func skipsWhatItCannotFindAndKeepsOrder() async {
        let recipe = atlanta
        let store = CrateStore(recipe: recipe, source: PatchySource(), remembers: false)
        await store.fill()
        let expected = recipe.albums.filter { $0.year != 1998 && $0.year != 2003 }.map(\.key)
        #expect(store.albums.map(\.id) == expected)
        #expect(store.problem == nil && !store.isFilling)
    }

    @Test func missesAreRetriedAfterAWeek() {
        let album = RecipeAlbum(artist: "A", title: "B", year: 2000)
        var memory = CrateMemory()
        #expect(memory.needsLookup(album))
        memory.misses[album.key] = .now
        #expect(!memory.needsLookup(album))
        #expect(memory.needsLookup(album, now: .now + 8 * 86_400))
        memory.matches[album.key] = CrateAlbum(id: "1", title: "B", artist: "A", year: 2000, artwork: nil, color: nil, tracks: 9)
        #expect(!memory.needsLookup(album, now: .now + 8 * 86_400))
    }
}

struct FlipMathTests {
    @Test func flicksMoveTheRightWay() {
        #expect(FlipMath.steps(moved: 0.1, heading: 0.1) == 0)
        #expect(FlipMath.steps(moved: 0.2, heading: 0.6) == 1)
        #expect(FlipMath.steps(moved: -0.3, heading: -2.4) == -2)
        #expect(FlipMath.steps(moved: 0.5, heading: 9) == FlipMath.maxSkip)
        #expect(FlipMath.steps(moved: 0.5, heading: -0.5) == 0)
    }

    @Test func theEndsHold() {
        #expect(FlipMath.held(-0.9, index: 0, count: 10) >= -0.1)
        #expect(FlipMath.held(0.9, index: 9, count: 10) <= 0.1)
        #expect(FlipMath.held(0.9, index: 3, count: 10) == 0.9)
        #expect(FlipMath.window(around: 0, count: 1) == [0])
        #expect(FlipMath.window(around: 9, count: 10).last == 9)
    }
}

struct StockingTests {
    private let now = Date(timeIntervalSince1970: 1_798_000_000) // late December 2026

    private func album(_ title: String, by artist: String = "Artist", _ released: String, compilation: Bool = false) -> PoolAlbum {
        PoolAlbum(album: CrateAlbum(id: title + artist, title: title, artist: artist, year: Int(released.prefix(4))!, artwork: nil, color: nil),
                  released: released, isCompilation: compilation)
    }

    @Test func leavesOutSinglesAndEPs() {
        #expect(!Stocking.isFullAlbum(title: "Song - Single", isSingle: false, tracks: 4))
        #expect(!Stocking.isFullAlbum(title: "Four Songs - EP", isSingle: false, tracks: 5))
        #expect(!Stocking.isFullAlbum(title: "Four Songs EP", isSingle: false, tracks: 6))
        #expect(!Stocking.isFullAlbum(title: "Song", isSingle: true, tracks: 12))
        #expect(Stocking.isFullAlbum(title: "A Love Supreme", isSingle: false, tracks: 4))
        #expect(Stocking.isFullAlbum(title: "Deep", isSingle: false, tracks: 9))
    }

    @Test func sortsNewOldAndUnreleased() throws {
        var pools = Pools()
        pools.yourArtists = [album("Fresh", "2026-12-01"), album("Fresher", "2026-12-18"),
                             album("Not out yet", "2027-02-01"), album("Hits", "2026-11-01", compilation: true)]
            + (1...6).map { album("Old \($0)", "1999-01-0\($0)") }
        pools.library = [album("Old 1", "1999-01-01")]
        let crates = Stocking.crates(from: pools, now: now)
        let new = try #require(crates.first { $0.id == "new-your-artists" })
        #expect(new.albums.map(\.title) == ["Fresher", "Fresh"])
        let deeper = try #require(crates.first { $0.id == "deeper" })
        #expect(Set(deeper.albums.map(\.title)) == Set((2...6).map { "Old \($0)" }))
        #expect(!crates.contains { $0.albums.contains { $0.title == "Not out yet" } })
    }

    @Test func splitsGenresIntoNarrowerOnes() throws {
        let jazz = (0..<30).map { i in
            var one = album("J\(i)", "\(i < 12 ? 1959 : 1965)-01-01")
            one.genres = i < 12 ? ["Hard Bop", "Jazz", "Music"] : i < 15 ? ["Bebop", "Jazz"] : ["Jazz", "Music"]
            return one
        }
        let crates = Stocking.crates(from: Pools(charts: [.init(genre: "Jazz", albums: jazz)]), now: now)
        #expect(crates.first { $0.id == "genre-Jazz" }?.albums.count == 30)
        #expect(crates.first { $0.id == "genre-Jazz-Hard Bop" }?.albums.count == 12)
        #expect(crates.filter { $0.aisle == .genre }.count == 2) // Too few Bebop albums for a crate.
        #expect(crates.first { $0.id == "decade-1950" }?.albums.count == 12)
        #expect(Set(crates.map(\.id)).count == crates.count)
        #expect(Stocking.featured(from: crates, now: now).count <= 8)
    }

    @Test func keepsFolkOutOfBlues() {
        func tagged(_ name: String, _ count: Int, _ genres: [String]) -> [PoolAlbum] {
            (0..<count).map { var one = album("\(name)\($0)", "2001-01-01"); one.genres = genres; return one }
        }
        let blues = tagged("B", 12, ["Blues", "Music"]) + tagged("F", 12, ["Folk", "Blues"]) + tagged("E", 3, ["Electric Blues", "Blues"])
        let songs = tagged("S", 12, ["Singer/Songwriter"]) + tagged("G", 4, ["Folk", "Singer/Songwriter"])
        let homes = Stocking.narrowGenres(in: [.init(genre: "Blues", albums: blues), .init(genre: "Singer/Songwriter", albums: songs)])
        #expect(homes == ["Folk": "Singer/Songwriter", "Electric Blues": "Blues"])
    }

    @Test func givesEveryCrateItsOwnFront() {
        let a = album("A", "2001-01-01").album, b = album("B", "2001-01-01").album, c = album("C", "2001-01-01").album
        var fronts = FrontCovers()
        fronts.assign([(id: "big", albums: [a, b, c]), (id: "small", albums: [a]), (id: "middle", albums: [a, b])])
        #expect(fronts.leads == ["small": "AArtist", "middle": "BArtist", "big": "CArtist"])
        #expect(fronts.preview("big", [a, b, c]).map(\.title) == ["C", "A", "B"])
        // Fronts stay put when more crates arrive, and a repeat is better than none.
        fronts.assign([(id: "new", albums: [a]), (id: "big", albums: [a, b, c]), (id: "small", albums: [a]), (id: "middle", albums: [a, b])])
        #expect(fronts.leads == ["small": "AArtist", "middle": "BArtist", "big": "CArtist", "new": "AArtist"])
    }

    @Test func countsEditionsAsOneAlbum() {
        let albums = [album("Aquemini", by: "OutKast", "1998-09-29"), album("Aquemini (Deluxe)", by: "Outkast", "2018-01-01")].map(\.album)
        #expect(Stocking.withoutRepeats(albums).count == 1)
    }

    @Test func readsMixedRecommendations() throws {
        let json = """
        {"data":[{"relationships":{"contents":{"data":[
        {"id":"1","type":"albums","attributes":{"name":"A","artistName":"B","releaseDate":"1996","trackCount":12,"playParams":{"id":"1"}}},
        {"id":"p","type":"playlists","attributes":{"name":"Mix"}},
        {"id":"2","type":"albums","attributes":{"name":"C - EP","artistName":"D","releaseDate":"2020-01-01","trackCount":5,"playParams":{"id":"2"}}}
        ]}}},{"relationships":{}}]}
        """
        let reply = try JSONDecoder().decode(RecommendationPayload.self, from: Data(json.utf8))
        let albums = reply.data.flatMap { $0.relationships?.contents?.albums ?? [] }.compactMap(Stocking.album)
        #expect(albums.map(\.album.id) == ["1"] && albums.first?.released == "1996-01-01")
    }
}

private func record(_ title: String, by artist: String, _ year: Int = 2000, tracks: Int? = 10) -> CrateAlbum {
    CrateAlbum(id: title + artist, title: title, artist: artist, year: year, artwork: nil, color: nil, tracks: tracks)
}

private func pool(_ albums: [CrateAlbum]) -> [PoolAlbum] { albums.map { PoolAlbum(album: $0, released: "\($0.year)-01-01") } }

struct HeardTests {
    private func plays(_ count: Int, _ album: String, _ artist: String) -> [Play] {
        (0..<count).map { Play(track: "T\($0)", album: album, artist: artist) }
    }

    @Test func needsMoreThanHalf() {
        var heard = HeardRecord()
        heard.add(plays(5, "ATLiens", "OutKast"))
        #expect(!heard.isHeard(record("ATLiens", by: "OutKast")))
        heard.add(plays(5, "ATLiens", "OutKast")) // The same tracks again change nothing.
        #expect(!heard.isHeard(record("ATLiens", by: "OutKast")))
        heard.add(plays(6, "ATLiens (Deluxe)", "Outkast feat. Raekwon"))
        #expect(heard.isHeard(record("ATLiens", by: "OutKast")))
        #expect(!heard.isHeard(record("ATLiens", by: "Someone Else")))
        #expect(!heard.isHeard(record("ATLiens", by: "OutKast", tracks: nil)))
    }

    @Test func marksBeatCounting() throws {
        var heard = HeardRecord()
        let album = record("Aquemini", by: "OutKast")
        heard.mark(album, heard: true)
        #expect(heard.isHeard(album))
        heard.add(plays(10, "Aquemini", "OutKast"))
        heard.mark(album, heard: false)
        #expect(!heard.isHeard(album))
        #expect(try JSONDecoder().decode(HeardRecord.self, from: JSONEncoder().encode(heard)) == heard)
    }

    @Test func trustsFavoritesAndOldRecords() throws {
        var heard = HeardRecord()
        heard.addFavorites([Play(track: "", album: "Born to Die (Deluxe Version)", artist: "Lana Del Rey")])
        #expect(heard.isHeard(record("Born To Die", by: "Lana Del Rey")))
        heard.mark(record("Born to Die", by: "Lana Del Rey"), heard: false)
        #expect(!heard.isHeard(record("Born to Die", by: "Lana Del Rey")))
        // A record saved before favorites existed keeps its marks.
        let old = #"{"plays":{},"marks":{"aquemini|outkast":true}}"#
        #expect(try JSONDecoder().decode(HeardRecord.self, from: Data(old.utf8)).isHeard(record("Aquemini", by: "OutKast")))
    }

    @Test func readsReplayAndHeavyRotation() throws {
        let replay = #"{"data":[{"id":"y","views":{"top-albums":{"data":[{"id":"p","relationships":{"album":{"data":[{"id":"123","type":"albums"}]}}},{"id":"q","relationships":{"album":{"data":[{"id":"l.x"}]}}}]}}}]}"#
        #expect(try JSONDecoder().decode(ReplayPayload.self, from: Data(replay.utf8)).ids(in: "top-albums", of: "album") == ["123"])
        let mixed = #"{"data":[{"type":"library-albums","attributes":{"name":"A","artistName":"B"}},{"type":"stations","attributes":{"name":"C"}}]}"#
        #expect(try JSONDecoder().decode(MixedPage.self, from: Data(mixed.utf8)).albums.map(\.album) == ["A"])
    }

    @Test func countsWhatPlayedWhileAsleep() {
        let tracks = (0..<6).map { AlbumTrack(id: "\($0)", title: "T\($0)", disc: 1, number: $0 + 1, duration: 200) }
        #expect(PlayMath.playedThrough(tracks, from: 0, to: 3, in: 620).map(\.id) == ["0", "1", "2"])
        #expect(PlayMath.playedThrough(tracks, from: 0, to: 3, in: 20).isEmpty)
        #expect(PlayMath.playedThrough(tracks, from: 0, to: 5, in: 100).isEmpty)
        #expect(PlayMath.playedThrough(tracks, from: 3, to: 1, in: 900).isEmpty)
    }
}

struct DigTrailTests {
    private let crate = (0..<6).map { record("Crate \($0)", by: "A\($0)", 1994 + $0) }

    @Test func ranksBySuggestionsAndSkipsRepeats() {
        var trail = DigTrail()
        trail.add(crate)
        #expect(trail.nextSeeds().count == 4 && trail.nextSeeds().count == 2 && trail.nextSeeds().isEmpty)
        var heard = HeardRecord()
        let known = record("Known", by: "K", 1996), twice = record("Twice", by: "T", 1997), once = record("Once", by: "O", 1995)
        heard.mark(known, heard: true)
        let copy = record("Crate 1 (Deluxe Edition)", by: "A1", 1995)
        let picks = trail.pick(from: [pool([known, once, twice, copy]), pool([known, twice])], heard: heard)
        #expect(picks.map(\.title) == ["Twice", "Once", "Known"])
        #expect(trail.pick(from: [pool([twice, once])], heard: heard).isEmpty)
        #expect(trail.nextSeeds().map(\.title) == ["Twice", "Once", "Known"])
    }

    @Test func staysNearTheYearsAndLimitsArtists() {
        var trail = DigTrail()
        trail.add(crate) // 1994 to 1999
        let far = record("Far", by: "F", 1970)
        #expect(trail.pick(from: [pool([far, record("Near", by: "N", 1998)])], heard: HeardRecord()).map(\.title) == ["Near"])
        // A thin round loosens the years a little.
        #expect(trail.pick(from: [pool([record("Just outside", by: "J", 2002)])], heard: HeardRecord()).count == 1)
        let many = (0..<9).map { record("M\($0)", by: "Prolific", 1996) }
        #expect(trail.pick(from: [pool(many)], heard: HeardRecord()).count == DigTrail.perArtist)
    }
}

@MainActor
struct DiggerTests {
    @Test func digsOnAndOnWithoutRepeats() async {
        let digger = Digger(source: SampleSource())
        let crate = (0..<5).map { record("C\($0)", by: "A\($0)") }
        for _ in 0..<3 { await digger.dig(from: crate, heard: HeardRecord()) }
        #expect(digger.found.count >= 40 && !digger.reachedEnd)
        #expect(Set(digger.found.map(\.id)).count == digger.found.count)
    }

    @Test func aBadConnectionIsNotTheEnd() async {
        let digger = Digger(source: PatchySource())
        await digger.dig(from: [record("C", by: "A")], heard: HeardRecord())
        #expect(digger.couldNotReach && !digger.reachedEnd && !digger.isDigging)
    }
}

@MainActor
struct PlayerTests {
    @Test func movesThroughAnAlbum() async {
        let player = Player(source: SampleSource())
        await player.play(record("C", by: "A"))
        #expect(player.trackIndex == 0 && player.isPlaying && player.tracks.count == 12)
        await player.next()
        #expect(player.trackIndex == 1)
        player.seek(to: 60)
        #expect(player.elapsed >= 60)
        await player.previous() // Past three seconds, back means the start of the track.
        #expect(player.trackIndex == 1 && player.elapsed < 3)
        await player.previous()
        #expect(player.trackIndex == 0)
    }
}

struct CreditsTests {
    @Test func gathersPeopleByJob() throws {
        let json = """
        {"relations":[{"type":"producer","attributes":["executive"],"artist":{"name":"Boss"}},
          {"type":"photography","artist":{"name":"Eye"}},{"type":"phonographic copyright","label":{"name":"X"}}],
         "media":[{"tracks":[
          {"position":1,"recording":{"relations":[{"type":"instrument","attributes":["guitar"],"artist":{"name":"Ann"}},
            {"type":"producer","attributes":[],"artist":{"name":"Pat"}},
            {"type":"performance","work":{"relations":[{"type":"composer","artist":{"name":"Cy"}}]}}]}},
          {"position":2,"recording":{"relations":[{"type":"instrument","attributes":["guest","piano"],"artist":{"name":"Ann"}},
            {"type":"vocal","attributes":["lead vocals"],"artist":{"name":"Bea"}},
            {"type":"producer","attributes":[],"artist":{"name":"Pat"}}]}}]}]}
        """
        let credits = try JSONDecoder().decode(MBRelease.self, from: Data(json.utf8)).credits
        #expect(credits.sections.map(\.title) == ["Produced by", "Performed by", "Written by", "Artwork"])
        #expect(credits.sections[0].people == [.init(name: "Boss", roles: "executive producer", tracks: ""), .init(name: "Pat", roles: "", tracks: "")])
        #expect(credits.sections[1].people == [.init(name: "Ann", roles: "guitar, piano", tracks: ""), .init(name: "Bea", roles: "lead vocals", tracks: "track 2")])
        #expect(credits.sections[2].people == [.init(name: "Cy", roles: "", tracks: "track 1")])
    }

    @Test func picksTheRightRelease() throws {
        let json = """
        {"releases":[{"id":"far","title":"ATLiens","track-count":30,"artist-credit":[{"name":"OutKast"}]},
         {"id":"wrong","title":"ATLiens Remixed","track-count":10,"artist-credit":[{"name":"OutKast"}]},
         {"id":"beats","title":"ATLiens","track-count":10,"disambiguation":"instrumentals","artist-credit":[{"name":"OutKast"}]},
         {"id":"song","title":"ATLiens","track-count":10,"release-group":{"primary-type":"Single"},"artist-credit":[{"name":"OutKast"}]},
         {"id":"late","title":"ATLiens","date":"2010","track-count":10,"artist-credit":[{"name":"OutKast"}]},
         {"id":"first","title":"ATLiens","date":"1996-08-27","track-count":10,"artist-credit":[{"name":"OutKast"}]}]}
        """
        let found = try JSONDecoder().decode(MBSearch.self, from: Data(json.utf8))
        #expect(found.candidates(for: record("ATLiens", by: "Outkast")).map(\.id) == ["first", "late", "far"])
    }
}
