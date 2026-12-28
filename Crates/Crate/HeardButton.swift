import SwiftUI

/// Marks an album as heard, or takes the mark away.
struct HeardButton: View {
    let album: CrateAlbum
    @Environment(AppModel.self) private var model

    var body: some View {
        let isHeard = model.heard.isHeard(album)
        Button {
            withAnimation { model.heard.mark(album, heard: !isHeard) }
        } label: {
            Label("Heard", systemImage: isHeard ? "checkmark.circle.fill" : "circle")
        }
        .accessibilityLabel(isHeard ? "Mark as unheard" : "Mark as heard")
        .sensoryFeedback(.selection, trigger: isHeard)
    }
}

/// The small check on the cover of an album you've heard.
struct HeardBadge: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Theme.accent, in: .circle)
            .overlay { Circle().stroke(Theme.paper, lineWidth: 1.5) }
            .padding(8)
            .allowsHitTesting(false)
            .accessibilityLabel("Heard")
    }
}
