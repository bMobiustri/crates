import SwiftUI

/// The bar along the bottom that shows what's playing on every screen.
struct MiniPlayer: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        Group {
            if let album = player.album {
                HStack(spacing: 12) {
                    CoverView(album: album, size: .thumb)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(player.trackTitle ?? album.title).font(Theme.font(16, .callout))
                        Text(album.artist).font(Theme.font(14, .footnote)).foregroundStyle(Theme.muted)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
            }
        }
        .foregroundStyle(Theme.ink)
        .alert("Playback", isPresented: Binding(get: { player.problem != nil }, set: { if !$0 { player.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.problem ?? "")
        }
    }
}
