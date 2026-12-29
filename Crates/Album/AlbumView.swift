import SwiftUI

struct AlbumView: View {
    let album: CrateAlbum
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @State private var tracks: [AlbumTrack] = []
    @State private var problem: String?

    private var isCurrent: Bool { player.album?.id == album.id }
    private var hasDiscs: Bool { (tracks.last?.disc ?? 1) > 1 }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                SleeveView(album: album)
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                    .padding(.bottom, 20)
                Text(album.title).font(Theme.font(28, .title))
                    // A one-word title shrinks to fit instead of breaking mid-word.
                    .lineLimit(album.title.contains(" ") ? nil : 1)
                    .minimumScaleFactor(0.6)
                Text("\(album.artist), \(String(album.year))")
                    .font(Theme.font(18, .body)).foregroundStyle(Theme.muted)
                    .padding(.top, 2)
                HStack(spacing: 10) {
                    playButton
                    HeardButton(album: album).buttonStyle(.paperLabel)
                }
                .padding(.top, 18)
                keepButtons
                    .padding(.top, 10)
                    .padding(.bottom, 18)
                trackList
            }
            .padding(20)
        }
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: album.id) { await loadTracks() }
        .task(id: album.id) { await model.keeper.check(album) }
    }

    private var playButton: some View {
        Button {
            Task {
                if isCurrent, !player.isStarting { await player.togglePlayPause() } else { await player.play(album) }
            }
        } label: {
            Label(isCurrent && player.isPlaying ? "Pause" : "Play album",
                  systemImage: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.primaryLabel)
    }

    private var keepButtons: some View {
        let isSaved = model.keeper.saved.contains(album.id)
        return HStack(spacing: 10) {
            Button { Task { await model.keeper.save(.album(album)) } } label: {
                Label(isSaved ? "In Library" : "Save to Library", systemImage: isSaved ? "checkmark" : "plus")
                    .frame(maxWidth: .infinity)
            }
            .disabled(isSaved || model.keeper.isBusy)
            Button { model.keeper.choosing = .album(album) } label: {
                Label("Playlist", systemImage: "text.badge.plus").frame(maxWidth: .infinity)
            }
            .accessibilityLabel("Add to playlist")
        }
        .buttonStyle(.paperLabel)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    @ViewBuilder private var trackList: some View {
        if let problem {
            VStack(alignment: .leading, spacing: 12) {
                Text("Couldn't load the tracks. \(problem)").foregroundStyle(Theme.muted)
                Button("Try again") { Task { await loadTracks() } }.buttonStyle(.primaryLabel)
            }
            .font(Theme.font(16, .body))
        }
        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
            if hasDiscs, index == 0 || tracks[index - 1].disc != track.disc {
                Text("Disc \(track.disc)").font(Theme.font(16, .headline)).padding(.top, 16).padding(.bottom, 6)
            }
            row(track)
        }
    }

    private func row(_ track: AlbumTrack) -> some View {
        let isOn = isCurrent && player.trackID == track.id
        return HStack(spacing: 0) {
            Button { Task { await player.play(album, from: track) } } label: {
                HStack(spacing: 14) {
                    Text("\(track.number)").foregroundStyle(isOn ? Theme.accent : Theme.muted).frame(width: 26, alignment: .leading)
                    Text(track.title).lineLimit(2).multilineTextAlignment(.leading)
                        .foregroundStyle(isOn ? Theme.accent : Theme.ink)
                    Spacer(minLength: 8)
                    if let duration = track.duration {
                        Text(Duration.seconds(duration), format: .time(pattern: .minuteSecond))
                            .foregroundStyle(Theme.muted).monospacedDigit()
                    }
                }
                .font(Theme.font(17, .body))
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            SongMenu(track: track, album: album)
        }
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
    }

    private func loadTracks() async {
        problem = nil
        do { tracks = try await model.source.tracks(of: album) } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}
