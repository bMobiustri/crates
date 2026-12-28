import SwiftUI

/// The bar along the bottom that shows what's playing on every screen.
struct MiniPlayer: View {
    @Binding var isPlayerOpen: Bool
    @Environment(Player.self) private var player

    var body: some View {
        Group {
            if let album = player.album {
                HStack(spacing: 12) {
                    Button { isPlayerOpen = true } label: {
                        HStack(spacing: 12) {
                            CoverView(album: album, size: .thumb)
                                .frame(width: 48, height: 48)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(player.trackTitle ?? album.title).font(Theme.font(16, .callout))
                                Text(album.artist).font(Theme.font(14, .footnote)).foregroundStyle(Theme.muted)
                            }
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the player")
                    Button {
                        Task { await player.togglePlayPause() }
                    } label: {
                        ZStack {
                            Circle().fill(Theme.accent)
                            if player.isStarting {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 19)).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 48, height: 48)
                    }
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.paper.ignoresSafeArea(edges: .bottom))
                .overlay(alignment: .top) { Theme.line.frame(height: 1) }
                .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded {
                    if $0.translation.height < -30 { isPlayerOpen = true }
                })
            }
        }
        .foregroundStyle(Theme.ink)
        .playbackAlert(player, isOn: !isPlayerOpen)
    }
}

extension View {
    /// Says what went wrong with playback, on whichever screen is in front.
    func playbackAlert(_ player: Player, isOn: Bool) -> some View {
        alert("Playback", isPresented: Binding(get: { isOn && player.problem != nil }, set: { if !$0 { player.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.problem ?? "")
        }
    }
}
