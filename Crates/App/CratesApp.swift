import SwiftUI

@main
struct CratesApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.player)
                .preferredColorScheme(.light)
        }
    }
}
