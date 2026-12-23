import SwiftUI

/// Square album art. Shows the best copy already in memory at once, then sharpens.
struct CoverView: View {
    let album: CrateAlbum
    let size: CoverSize
    @State private var image: UIImage?
    @State private var shownID: String?

    var body: some View {
        let ready = shownID == album.id ? image : nil
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if album.artwork == nil {
                    SampleCover(seed: album.id)
                } else if let picture = ready ?? CoverStore.shared.bestInMemory(album, upTo: size) {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    placeholder
                }
            }
            .clipped()
            .task(id: album.id) {
                guard album.artwork != nil else { return }
                let loaded = await CoverStore.shared.image(for: album, size: size)
                if let loaded, !Task.isCancelled {
                    image = loaded
                    shownID = album.id
                }
            }
            .accessibilityElement()
            .accessibilityLabel("\(album.title) by \(album.artist)")
            .accessibilityAddTraits(.isImage)
    }

    /// The cover's own color and name, so a slow connection never shows a blank square.
    private var placeholder: some View {
        Rectangle()
            .fill(album.color.flatMap(Color.init(hex:)) ?? Theme.line)
            .overlay {
                Text(album.title)
                    .font(Theme.font(14, .footnote))
                    .multilineTextAlignment(.center)
                    .padding(6)
                    .background(Theme.paper)
                    .padding(8)
            }
    }
}

/// Geometric stand-in covers for the Simulator.
struct SampleCover: View {
    let seed: String

    var body: some View {
        Canvas { context, size in
            var random = SeededRandom(seed: seed.utf8.reduce(5381) { ($0 << 5) &+ $0 &+ UInt64($1) })
            let colors = ["1f5c57", "a63a1e", "2b2a4c", "e2a12e", "36543b", "3e6fa3", "1c1c1c", "e9d9b6"]
                .shuffled(using: &random).map { Color(hex: $0)! }
            let side = size.width
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(colors[0]))
            switch Int.random(in: 0..<4, using: &random) {
            case 0:
                let d = side * .random(in: 0.35...0.7, using: &random)
                context.fill(Path(ellipseIn: CGRect(x: (side - d) / 2, y: (side - d) / 2, width: d, height: d)),
                             with: .color(colors[1]))
            case 1:
                for i in stride(from: 0, to: 8, by: 2) {
                    context.fill(Path(CGRect(x: side / 8 * CGFloat(i), y: 0, width: side / 8, height: side)),
                                 with: .color(colors[1]))
                }
            case 2:
                var half = Path()
                half.addLines([.zero, CGPoint(x: side, y: 0), CGPoint(x: 0, y: side)])
                context.fill(half, with: .color(colors[1]))
            default:
                context.fill(Path(CGRect(x: 0, y: side / 3, width: side, height: side / 3)), with: .color(colors[1]))
                context.fill(Path(CGRect(x: 0, y: side * 2 / 3, width: side, height: side / 3)), with: .color(colors[2]))
            }
        }
    }
}
