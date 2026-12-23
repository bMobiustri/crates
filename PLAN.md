# Crates (iOS) — Plan

Status: APPROVED 2026-12-01. Step 1 code written; waiting on first run on the phone.

Fresh start as of 2026-12-01. Only the name and concept carry over from the earlier Mac project (now in `~/Developer/Archive_Crates`); none of its code or decisions do.

## 1. What it is

An album-only music discovery app and player for iPhone, built on Apple Music. It should feel like a record store: big covers, bins to flip through, and no end of crates to dig in.

Done for v1: near-endless crates of albums that can be browsed and played.

For: Roman, and possibly one friend through a beta.

## 2. The main constraint

Apple Music will play any album and provides some lists, but it cannot fill a crate like "Atlanta Hip-Hop, 1994–2006" by itself. Crates therefore come from two kinds of sources.

- Apple-sourced crates: charts by genre, personal recommendations, new releases, and albums by artists in the library. Singles and EPs are filtered out. These refresh on their own.
- Recipe crates: year, scene, genre-era and themed crates. A list of artist and album names is produced outside the app (AI, later review sites), then matched to the Apple Music catalog so each album has artwork and plays.

## 3. Decisions

| Area | Decision | Why |
|---|---|---|
| Platform | iPhone only, iOS 26 or later | Personal app, no need to support old versions |
| Tech | Swift, SwiftUI, MusicKit | Apple's standard, fastest path to a snappy native app |
| Project location | `~/Developer/Crates` | Roman's choice |
| App identifier | `com.romanalcocer.Crates` | Same identifier as before, so MusicKit may already be enabled for it |
| Data | Stored on the phone; no server, no accounts | Simplest and fastest for one user |
| Recipe crates in v1 | Pre-made: generated in chat with Claude, shipped as data files inside the app | Approved by Roman; avoids a backend and an AI key in the app |
| In-app AI crates | Later | Needs a small backend |
| Review-site crates | Later | Pitchfork has no public API; needs its own investigation |
| Speed | Cache crates and artwork; Floor opens from cache, refreshes in background | "Fast" is a must-have |
| Unheard | An album is heard once more than 50% of its tracks have been played (Apple Music history plus plays inside Crates) | Roman's rule |
| Distribution | Run from Xcode to Roman's phone; TestFlight for a friend later | Friend needs their own Apple Music subscription |

## 4. Screens

- The Floor (home): a few featured crates up top, then the Aisles.
- The Aisles: New, Throwback, By Year, By Genre, Themes, From Your Library. Each aisle is a row or page of crates.
- Crate: a wall of large covers, a Flip Through mode showing one large cover at a time, and an "Unheard only" filter.
- Album: large cover, track list, play album or play a track.
- Mini player: always available at the bottom, expands to now playing.

Navigation stays shallow: Floor → Crate → Album.

## 5. Build steps

Each step ends with something runnable on the phone.

1. **Setup (in progress):** new project, Apple Music sign-in, play one album. Code is written and passes a compile check. Not yet run on a phone.
2. One crate end to end: "Atlanta Hip-Hop, 1994–2006" with wall, flip, album page, playback and mini player.
3. Floor and Aisles, filled with Apple-sourced crates, albums only.
4. Recipe crates: a first batch of roughly 50 across year, genre and theme, plus the Unheard filter.
5. Design pass: wood, mid-century modern, iPod Video. Two or three mockup directions to choose from first.
6. Later: Want to Listen tagging and playlists, review-site crates, in-app AI crates, TestFlight for a friend, other platforms.

## 6. How we work

- Claude writes the code into the project folder on the Mac and checks that it compiles. Roman presses Run and reports how it feels.
- No code pasted in chat; explanations in plain language.
- Small steps, one at a time. This file is updated as decisions are made.
- Playback is tested on the real phone.

## 7. Out of scope for v1

Songs-first views, singles and EPs, social features, non-Apple streaming services, iPad, Mac, sync between devices.

## 8. What's in the project so far

- `Crates.xcodeproj` — the Xcode project. Any file added to the `Crates` folder is picked up automatically.
- `Crates/CratesApp.swift` — app entry point.
- `Crates/MusicSession.swift` — the single connection to Apple Music: permission, subscription check, catalog search, playback.
- `Crates/SetupCheckView.swift` — temporary step 1 screen (connect, show one album, play it). Replaced by the Floor later.

## 9. One-time setup on Roman's side (before the first run)

1. Install the iOS platform in Xcode (Settings > Components). The Mac only had macOS support installed.
2. Pick the developer team in Xcode (Crates target > Signing & Capabilities).
3. Confirm MusicKit is enabled for `com.romanalcocer.Crates` at developer.apple.com (Identifiers > App Services).
4. Connect the iPhone, turn on Developer Mode if asked, press Run.
