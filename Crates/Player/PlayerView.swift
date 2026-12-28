import AVKit
import SwiftUI

/// The full player: the record that's on, where you are in it, and its tracks.
struct PlayerView: View {
    let openAlbum: (CrateAlbum) -> Void
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    /// Where the thumb is while scrubbing.
    @State private var scrubbing: TimeInterval?

    var body: some View {
        ScrollView {
            if let album = player.album {
                VStack(spacing: 0) {
                    CoverView(album: album, size: .hero)
                        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                        .padding(.bottom, 22)
                    names(album)
                    scrubber.padding(.top, 14)
                    controls.padding(.top, 10)
                    trackList(album).padding(.top, 26)
                }
                .padding(.horizontal, 28)
                .padding(.top, 40)
                .padding(.bottom, 30)
            }
        }
        .scrollIndicators(.hidden)
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.wall)
        .playbackAlert(player, isOn: true)
        .accessibilityAction(.escape) { dismiss() }
    }

    private func names(_ album: CrateAlbum) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(player.trackTitle ?? album.title)
                .font(Theme.font(24, .title2)).lineLimit(2).minimumScaleFactor(0.8)
            Button { openAlbum(album) } label: {
                HStack(spacing: 6) {
                    Text("\(album.title), \(album.artist)").lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                }
                .font(Theme.font(16, .callout)).foregroundStyle(Theme.muted)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the album")
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scrubber: some View {
        let length = max(player.duration ?? 0, 1)
        return TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let time = min(scrubbing ?? player.elapsed, length)
            VStack(spacing: 4) {
                Slider(value: Binding(get: { time }, set: { scrubbing = $0 }), in: 0...length) { isEditing in
                    if !isEditing, let target = scrubbing {
                        player.seek(to: target)
                        scrubbing = nil
                    }
                }
                .tint(Theme.accent)
                .accessibilityLabel("Position")
                .accessibilityValue(clock(time))
                HStack {
                    Text(clock(time))
                    Spacer()
                    Text("-" + clock(length - time))
                }
                .font(Theme.font(14, .footnote)).monospacedDigit().foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            }
        }
        .disabled(player.duration == nil)
        .opacity(player.duration == nil ? 0.4 : 1)
    }

    private var controls: some View {
        HStack {
            // Balances the AirPlay button, so Play sits in the middle.
            Color.clear.frame(width: 44, height: 44)
            Spacer()
            step("Previous track", "backward.fill") { await player.previous() }
            Spacer()
            Button { Task { await player.togglePlayPause() } } label: {
                ZStack {
                    Circle().fill(Theme.accent)
                    if player.isStarting {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30)).foregroundStyle(.white)
                    }
                }
                .frame(width: 78, height: 78)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Spacer()
            step("Next track", "forward.fill") { await player.next() }.disabled(!player.hasNext)
            Spacer()
            AirPlayButton().frame(width: 44, height: 44)
        }
    }

    private func step(_ label: String, _ symbol: String, _ action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Image(systemName: symbol).font(.system(size: 24)).frame(width: 56, height: 56).contentShape(.rect)
        }
        .buttonStyle(StepStyle())
        .accessibilityLabel(label)
    }

    private struct StepStyle: ButtonStyle {
        @Environment(\.isEnabled) private var isEnabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(!isEnabled ? 0.3 : configuration.isPressed ? 0.6 : 1)
        }
    }

    private func trackList(_ album: CrateAlbum) -> some View {
        VStack(spacing: 0) {
            ForEach(player.tracks) { track in
                let isOn = track.id == player.trackID
                Button { Task { await player.play(album, from: track) } } label: {
                    HStack(spacing: 12) {
                        Text("\(track.number)").frame(width: 26, alignment: .leading)
                            .foregroundStyle(isOn ? Theme.accent : Theme.muted)
                        Text(track.title).lineLimit(1)
                        Spacer(minLength: 8)
                        if isOn { Image(systemName: "speaker.wave.2.fill").font(.system(size: 13)).accessibilityHidden(true) }
                    }
                    .font(Theme.font(16, .body))
                    .foregroundStyle(isOn ? Theme.accent : Theme.ink)
                    .frame(minHeight: 46)
                    .contentShape(.rect)
                    .overlay(alignment: .top) { Theme.line.frame(height: 1) }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func clock(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond))
    }
}

/// Apple's own button for choosing speakers and headphones.
private struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(Theme.ink)
        view.activeTintColor = UIColor(Theme.accent)
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
