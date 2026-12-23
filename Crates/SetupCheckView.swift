import SwiftUI
import MusicKit

/// Step 1 screen: proves that sign-in, catalog lookup, artwork, and playback all work.
/// This gets replaced by The Floor in a later step.
struct SetupCheckView: View {
    @Environment(MusicSession.self) private var music
    @ObservedObject private var playerState = ApplicationMusicPlayer.shared.state

    private var isPlaying: Bool { playerState.playbackStatus == .playing }

    var body: some View {
        VStack(spacing: 24) {
            Text("Crates")
                .font(.largeTitle.bold())

            switch music.authStatus {
            case .authorized:
                albumSection
            case .notDetermined:
                Text("Crates needs access to Apple Music to browse and play albums.")
                    .multilineTextAlignment(.center)
                Button("Connect Apple Music") {
                    Task { await music.connect() }
                }
                .buttonStyle(.borderedProminent)
            default:
                Text("Apple Music access is turned off for Crates. Turn it on in Settings > Apps > Crates.")
                    .multilineTextAlignment(.center)
            }

            if let message = music.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .task { await music.refresh() }
    }

    @ViewBuilder
    private var albumSection: some View {
        if let album = music.album {
            if let artwork = album.artwork {
                ArtworkImage(artwork, width: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(radius: 12, y: 6)
            }
            VStack(spacing: 4) {
                Text(album.title).font(.title3.bold())
                Text(album.artistName).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            if music.canPlayCatalog {
                Button {
                    Task {
                        if isPlaying {
                            music.pause()
                        } else if playerState.playbackStatus == .paused {
                            await music.resume()
                        } else {
                            await music.play(album)
                        }
                    }
                } label: {
                    Label(isPlaying ? "Pause" : "Play Album",
                          systemImage: isPlaying ? "pause.fill" : "play.fill")
                        .frame(maxWidth: 220)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Text("This Apple Account doesn't have an active Apple Music subscription, so playback is unavailable.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            }
        } else if music.isWorking {
            ProgressView("Finding an album…")
        } else {
            Button("Try Again") {
                Task { await music.refresh() }
            }
        }
    }
}
