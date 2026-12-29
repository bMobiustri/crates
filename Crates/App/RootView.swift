import SwiftUI

enum Route: Hashable {
    case aisle(Aisle)
    /// Carries the crate itself, so a background refresh can't change it while it's open.
    case crate(Crate)
    /// A crate written ahead of time, by its ID.
    case recipe(String)
    /// How Crates knows what you've heard.
    case heard
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var isPlayerOpen = false
    @State private var path = NavigationPath(LaunchOptions.firstScreen.map { [$0] } ?? [])

    var body: some View {
        if model.access == .ready {
            VStack(spacing: 0) {
                NavigationStack(path: $path) {
                    FloorView()
                        .navigationDestination(for: Route.self) { route in
                            switch route {
                            case .aisle(let aisle): AisleView(aisle: aisle)
                            case .heard: HeardView()
                            case .recipe(let id):
                                if let store = model.shelf.store(id) { RecipeCrateView(store: store) }
                            case .crate(let crate):
                                CrateView(id: crate.id, name: crate.name, detail: crate.detail, albums: crate.albums)
                            }
                        }
                        .navigationDestination(for: CrateAlbum.self) { AlbumView(album: $0) }
                }
                .keeping(model.keeper, isOn: !isPlayerOpen)
                MiniPlayer(isPlayerOpen: $isPlayerOpen)
            }
            .background(Theme.wall)
            .tint(Theme.ink)
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active else { return }
                Task { await model.freshen() }
            }
            .sheet(isPresented: $isPlayerOpen) {
                PlayerView { album in
                    isPlayerOpen = false
                    path.append(album)
                }
            }
            #if DEBUG
            .task {
                guard LaunchOptions.opensPlayer, let store = model.shelf.store("atlanta-hip-hop") else { return }
                await store.fill()
                guard let album = store.albums.first else { return }
                await model.player.play(album)
                isPlayerOpen = true
            }
            #endif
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
