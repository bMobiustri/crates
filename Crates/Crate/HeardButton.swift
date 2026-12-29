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
