import SwiftUI

/// Where Crates gets its idea of what you've heard, and how much each place knew.
struct HeardView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("What you've heard").font(Theme.font(32, .largeTitle)).accessibilityAddTraits(.isHeader)
                Text("An album counts as heard once you've played more than half its tracks, or when Apple Music lists it among your most played. Apple only shares part of your history, so mark the ones it misses with the Heard button.")
                    .font(Theme.font(16, .body)).foregroundStyle(Theme.muted)
                    .padding(.top, 8).padding(.bottom, 22)
                if model.heard.sources.isEmpty {
                    ProgressView("Asking Apple Music").font(Theme.font(16, .body)).frame(maxWidth: .infinity)
                }
                ForEach(model.heard.sources) { source in
                    HStack {
                        Text(source.name)
                        Spacer(minLength: 12)
                        Text(source.count).foregroundStyle(Theme.muted)
                    }
                    .font(Theme.font(17, .body))
                    .frame(minHeight: 48)
                    .overlay(alignment: .top) { Theme.line.frame(height: 1) }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(20)
        }
        .background(Theme.wall)
        .foregroundStyle(Theme.ink)
        .navigationBarTitleDisplayMode(.inline)
    }
}
