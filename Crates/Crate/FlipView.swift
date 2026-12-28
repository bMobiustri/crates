import SwiftUI

/// Thumbing through a bin: the front record drops away and the next one comes forward.
struct FlipView: View {
    let albums: [CrateAlbum]
    @Binding var index: Int
    @State private var drag = 0.0
    @State private var opened: CrateAlbum?
    @Environment(Player.self) private var player
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var current: CrateAlbum { albums[min(index, albums.count - 1)] }

    var body: some View {
        GeometryReader { space in
            let side = min(space.size.width - 40, space.size.height * 0.52)
            VStack(spacing: 0) {
                bin(side: side)
                    .frame(height: side + FlipMath.peek * CGFloat(FlipMath.visibleBehind), alignment: .top)
                    .zIndex(0)
                front.zIndex(1)
            }
        }
        .sensoryFeedback(.selection, trigger: index)
        // Marking the last record as heard can take it out of the bin.
        .onChange(of: albums.count) { _, count in index = min(index, max(0, count - 1)) }
        .navigationDestination(item: $opened) { AlbumView(album: $0) }
        .task(id: index) {
            CoverStore.shared.prefetch(albums.dropFirst(index).prefix(4), size: .hero)
            CoverStore.shared.prefetch(albums.dropFirst(index).prefix(14), size: .wall)
            // Once you pause on a record, get its tracks so Play starts fast.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            _ = try? await model.source.tracks(of: current)
        }
    }

    private func bin(side: CGFloat) -> some View {
        let position = Double(index) + drag
        return ZStack(alignment: .top) {
            ForEach(FlipMath.window(around: index, count: albums.count), id: \.self) { i in
                let pose = FlipMath.pose(depth: Double(i) - position, side: side)
                CoverView(album: albums[i], size: abs(i - index) <= 1 ? .hero : .wall)
                    .frame(width: side, height: side)
                    .shadow(color: .black.opacity(0.3), radius: 6, y: -2)
                    .scaleEffect(pose.scale, anchor: .top)
                    .rotation3DEffect(.degrees(reduceMotion ? 0 : pose.tilt), axis: (1, 0, 0), anchor: .bottom, perspective: 0.4)
                    .offset(y: pose.y)
                    .opacity(pose.opacity)
                    .zIndex(-Double(i))
                    .transition(.identity)
                    .accessibilityHidden(i != index)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .contentShape(.rect)
        .onTapGesture { opened = current }
        .gesture(flipGesture(side: side))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(current.title) by \(current.artist), \(String(current.year))")
        .accessibilityValue("\(index + 1) of \(albums.count)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { opened = current }
        .accessibilityAdjustableAction { move(by: $0 == .increment ? 1 : -1) }
    }

    private var front: some View {
        VStack(spacing: 16) {
            HStack(spacing: 0) {
                Button { opened = current } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current.title).font(Theme.font(21, .title3))
                            // A one-word title shrinks to fit instead of breaking mid-word.
                            .lineLimit(current.title.contains(" ") ? 2 : 1)
                            .minimumScaleFactor(0.6)
                        Text("\(current.artist), \(String(current.year))")
                            .font(Theme.font(16, .callout)).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                    .padding(.leading, 16)
                    .padding(.vertical, 10)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the album")
                HeardButton(album: current)
                    .labelStyle(StackedLabel())
                    .buttonStyle(.plain)
            }
            .background(Theme.paper, in: .rect(cornerRadius: 2))

            HStack(spacing: 12) {
                step("Previous album", "chevron.left", by: -1).disabled(index == 0)
                Button { Task { await player.play(current) } } label: {
                    Text("Play album").frame(maxWidth: .infinity)
                }
                .buttonStyle(.primaryLabel)
                step("Next album", "chevron.right", by: 1).disabled(index >= albums.count - 1)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxHeight: .infinity)
        .background { Wood().shadow(color: .black.opacity(0.35), radius: 10, y: -4).ignoresSafeArea(edges: .bottom) }
    }

    private func step(_ label: String, _ symbol: String, by amount: Int) -> some View {
        Button { move(by: amount) } label: {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 58, height: 50)
                .background(Theme.paper, in: .rect(cornerRadius: 3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Left or down goes deeper into the bin; right or up comes back. A hard flick skips several.
    private func flipGesture(side: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { drag = FlipMath.held(FlipMath.progress($0.translation, side: side), index: index, count: albums.count) }
            .onEnded { value in
                move(by: FlipMath.steps(moved: FlipMath.progress(value.translation, side: side),
                                        heading: FlipMath.progress(value.predictedEndTranslation, side: side)))
            }
    }

    private func move(by amount: Int) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.3)) {
            index = min(max(index + amount, 0), albums.count - 1)
            drag = 0
        }
    }
}

/// The icon over a small word, for tight spots.
private struct StackedLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 3) {
            configuration.icon.font(.system(size: 22)).foregroundStyle(Theme.accent)
            configuration.title.font(Theme.font(12, .caption)).foregroundStyle(Theme.muted)
        }
        .frame(width: 66)
        .frame(minHeight: 58)
        .contentShape(.rect)
    }
}

/// The bin's arithmetic, kept apart from the drawing so it can be tested.
enum FlipMath {
    static let visibleBehind = 4
    static let peek: CGFloat = 24
    static let maxSkip = 4

    struct Pose { var y: CGFloat; var scale: CGFloat; var tilt: Double; var opacity: Double }

    /// `depth` 0 is the front record, 1 the one behind it, and below 0 it has been flipped away.
    static func pose(depth: Double, side: CGFloat) -> Pose {
        let rest = peek * CGFloat(visibleBehind)
        if depth < 0 {
            let gone = min(-depth, 1)
            return Pose(y: rest + CGFloat(gone) * side * 1.7, scale: 1, tilt: -40 * gone, opacity: 1)
        }
        let back = min(depth, Double(visibleBehind) + 1)
        return Pose(y: rest - CGFloat(back) * peek, scale: 1 - CGFloat(back) * 0.043, tilt: 0,
                    opacity: depth > Double(visibleBehind) ? max(0, Double(visibleBehind) + 1 - depth) : 1)
    }

    /// Records that exist on screen, including just-flipped ones still falling.
    static func window(around index: Int, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let index = min(max(index, 0), count - 1)
        return Array(max(0, index - maxSkip)...min(count - 1, index + visibleBehind + maxSkip))
    }

    static func progress(_ t: CGSize, side: CGFloat) -> Double {
        Double((abs(t.width) > abs(t.height) ? -t.width : t.height) / side)
    }

    /// The first and last records give a little, then hold.
    static func held(_ progress: Double, index: Int, count: Int) -> Double {
        if progress < 0, index == 0 { return max(progress * 0.15, -0.1) }
        if progress > 0, index >= count - 1 { return min(progress * 0.15, 0.1) }
        return min(max(progress, -1), 1)
    }

    static func steps(moved: Double, heading: Double) -> Int {
        guard abs(heading) > 0.25, moved * heading > 0 else { return 0 }
        let whole = max(1, Int(abs(heading).rounded(.down)))
        return min(whole, maxSkip) * (heading > 0 ? 1 : -1)
    }
}
