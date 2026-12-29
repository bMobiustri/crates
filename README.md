# Crates

An album-only music discovery app and player for iPhone, built on Apple Music. It should feel like a record store: big covers, bins to flip through, and no end of crates to dig in.

**Status:** the Floor (home) and the Aisles, filled from Apple Music's charts, your recommendations and your library, plus 135 handwritten crates such as "Atlanta Hip-Hop, 1994–2006". Every crate has a wall of covers, Flip through, Unheard only, and Keep digging, which adds related albums past the end. Tap the mini player for the full player, and tap an album's cover to turn it over for the credits. Credits come from [MusicBrainz](https://musicbrainz.org), because Apple Music doesn't share them with other apps. Albums and songs can be saved to your Apple Music library or added to one of your playlists.

## Run it

Open `Crates.xcodeproj` in Xcode, choose an iPhone, and press Run. You need an Apple Music subscription, and an app ID registered with MusicKit in a paid Apple developer account.

Apple Music requests don't work in the Simulator, so it shows sample albums with drawn covers.

## How it fits together

- `Crates/Recipes`: crates written ahead of time, as lists of artist, title and year.
- `Crates/Music`: matches a recipe to the Apple Music catalog and remembers the result on the phone.
- `Crates/Library`: saving albums and songs to your library and playlists.
- `Crates/Floor`: the Floor, the Aisles, and the saved copy that makes them open at once.
- `Crates/Crate`, `Crates/Album`, `Crates/Player`: the screens and playback.
- `Crates/Design`: the Walnut look, and loading of cover art.
- `CratesTests`: tests for matching, filling, digging, what counts as heard, flipping and playing.

Check a new recipe before shipping it:

    python3 scripts/check_recipe.py Crates/Recipes/atlanta-hip-hop.json
