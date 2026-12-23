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
    }
}

struct RecipeTests {
    @Test func atlantaIsWellFormed() {
        let recipe = CrateRecipe.atlantaHipHop
        #expect(recipe.albums.count >= 40)
        #expect(Set(recipe.albums.map(\.key)).count == recipe.albums.count)
        #expect(recipe.albums.allSatisfy { (1994...2006).contains($0.year) })
    }

    @Test func readsAppleSearchAndSkipsUnplayable() throws {
        let json = """
        {"results":{"albums":{"data":[
        {"id":"1","attributes":{"name":"A","artistName":"B","releaseDate":"1996-08-27","trackCount":15,"isSingle":false,
        "contentRating":"explicit","artwork":{"url":"https://x/{w}x{h}.jpg","bgColor":"112233"},"playParams":{"id":"1"}}},
        {"id":"2","attributes":{"name":"C","artistName":"D"}}]}}}
        """
        let found = try SearchPayload.candidates(from: Data(json.utf8))
        #expect(found.count == 1 && found[0].year == 1996 && found[0].isExplicit)
        #expect(CoverStore.address(found[0].artwork, size: .wall)?.absoluteString == "https://x/600x600.jpg")
        #expect(try SearchPayload.candidates(from: Data(#"{"results":{}}"#.utf8)).isEmpty)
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
}

@MainActor
struct CrateStoreTests {
    @Test func skipsWhatItCannotFindAndKeepsOrder() async {
        let recipe = CrateRecipe.atlantaHipHop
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
