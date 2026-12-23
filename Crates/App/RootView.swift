import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.access == .ready {
            VStack(spacing: 0) {
                NavigationStack {
                    // Step 3 puts the Floor here. Until then the app opens on its one crate.
                    CrateView(store: model.crate)
                        .navigationDestination(for: CrateAlbum.self) { AlbumView(album: $0) }
                }
                MiniPlayer()
            }
            .background(Theme.wall)
            .tint(Theme.ink)
        } else {
            ConnectView()
        }
    }
}

struct ConnectView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 20) {
            Text("Crates").font(Theme.font(44, .largeTitle))
            if model.access == .denied {
                Text("Apple Music access is off. Turn it on for Crates in Settings to browse and play albums.")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.primaryLabel)
            } else {
                Text("Crates finds and plays albums through your Apple Music subscription.")
                Button("Connect Apple Music") { Task { await model.connect() } }
                    .buttonStyle(.primaryLabel)
            }
        }
        .font(Theme.font(18, .body))
        .multilineTextAlignment(.center)
        .foregroundStyle(Theme.ink)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.wall)
    }
}
