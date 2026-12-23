import SwiftUI

/// A crate seen from the front: covers standing in a wooden box with a paper label.
struct BinView: View {
    let name: String
    let detail: String
    let albums: [CrateAlbum]
    /// Small bins fit two across on an aisle's page.
    var isSmall = false

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { space in covers(width: space.size.width) }
                .frame(height: isSmall ? 118 : 196)
                .clipped()
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(Theme.font(isSmall ? 15 : 18, .headline)).lineLimit(isSmall ? 2 : 1)
                Text(detail).font(Theme.font(isSmall ? 12 : 14, .footnote)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: isSmall ? 52 : 42, alignment: .leading)
            .padding(.horizontal, isSmall ? 10 : 12)
            .padding(.vertical, 6)
            .background(Theme.paper, in: .rect(cornerRadius: 2))
            .padding(isSmall ? 8 : 12)
            .background { Wood().clipShape(.rect(cornerRadius: 3)).shadow(color: .black.opacity(0.25), radius: 5, y: 4) }
        }
        .foregroundStyle(Theme.ink)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(detail)")
        .accessibilityAddTraits(.isButton)
    }

    private func covers(width: CGFloat) -> some View {
        let shown = Array(albums.prefix(4))
        let side = isSmall ? width * 0.78 : width * 0.8
        let step = shown.count > 1 ? (width - side - 12) / CGFloat(shown.count - 1) : 0
        return ZStack(alignment: .topLeading) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, album in
                CoverView(album: album, size: .wall)
                    .frame(width: side, height: side)
                    .shadow(color: .black.opacity(0.3), radius: 4, y: -1)
                    .offset(x: width - side - 6 - CGFloat(i) * step, y: 6 + CGFloat(i) * 6)
                    .zIndex(-Double(i))
            }
        }
    }
}
