import Foundation

/// One album from an Apple Music search.
struct CatalogCandidate: Sendable {
    var id: String
    var title: String
    var artist: String
    var year: Int?
    var trackCount: Int
    var isSingle = false
    var isExplicit = false
    var isClean = false
    var artwork: String?
    var color: String?
}

/// Picks the search result that really is the album a recipe names.
/// Returning nothing is better than returning the wrong album.
enum AlbumMatcher {
    private static let unwanted: Set<String> = [
        "instrumental", "instrumentals", "karaoke", "tribute", "chopped", "screwed", "remix", "remixes", "remixed",
    ]

    static func best(for recipe: RecipeAlbum, in candidates: [CatalogCandidate]) -> CatalogCandidate? {
        var best: (candidate: CatalogCandidate, score: Int)?
        for candidate in candidates {
            guard let score = score(candidate, for: recipe) else { continue }
            if best == nil || score > best!.score { best = (candidate, score) }
        }
        return best?.candidate
    }

    static func score(_ candidate: CatalogCandidate, for recipe: RecipeAlbum) -> Int? {
        // Two tracks is enough when the name matches: many Fela Kuti albums are one song a side.
        guard !candidate.isSingle, candidate.trackCount >= 2 else { return nil }

        let artist = normalize(candidate.artist)
        let names = ([recipe.artist] + (recipe.aliases ?? [])).map(normalize)
        guard names.contains(where: { containsWords(artist, $0) || containsWords($0, artist) }) else { return nil }

        let wanted = normalize(recipe.title)
        let title = normalize(withoutCleanSuffix(candidate.title))
        let extraWords = Set(title.split(separator: " ").map(String.init))
            .subtracting(wanted.split(separator: " ").map(String.init))
        guard extraWords.isDisjoint(with: unwanted) else { return nil }

        var score: Int
        if title == wanted {
            score = 100
        } else if normalize(withoutBrackets(withoutCleanSuffix(candidate.title))) == normalize(withoutBrackets(recipe.title)) {
            score = 80
        } else if normalize(withoutBrackets(withoutEPSuffix(candidate.title))) == normalize(withoutBrackets(recipe.title)) {
            // Apple files some two-track LPs, such as Fela Kuti's, as EPs. A recipe only names real albums.
            score = 60
        } else {
            return nil
        }
        if candidate.trackCount < 6 { score -= 15 }
        if candidate.isExplicit { score += 5 }
        if candidate.isClean || withoutCleanSuffix(candidate.title) != candidate.title { score -= 30 }
        if let year = candidate.year, abs(year - recipe.year) <= 1 { score += 10 }
        return score
    }

    /// Lowercase words with accents and punctuation removed, so "Cee-Lo" equals "Cee Lo".
    static func normalize(_ text: String) -> String {
        let plain = text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "\\.{2,}|…", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "['’‘`.]", with: "", options: .regularExpression)
        return plain
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Some edited versions are titled "Name - Clean". They're a fallback when there's no original.
    private static func withoutCleanSuffix(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+-\\s+clean$", with: "", options: [.regularExpression, .caseInsensitive])
    }

    private static func withoutEPSuffix(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+-\\s+EP$", with: "", options: .regularExpression)
    }

    static func withoutBrackets(_ text: String) -> String {
        let stripped = text.replacingOccurrences(
            of: "\\s*[\\(\\[][^\\)\\]]*[\\)\\]]", with: "", options: .regularExpression)
        return stripped.isEmpty ? text : stripped
    }

    static func containsWords(_ text: String, _ words: String) -> Bool {
        !words.isEmpty && " \(text) ".contains(" \(words) ")
    }
}
