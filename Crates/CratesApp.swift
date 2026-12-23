import SwiftUI

@main
struct CratesApp: App {
    @State private var music = MusicSession()

    var body: some Scene {
        WindowGroup {
            SetupCheckView()
                .environment(music)
        }
    }
}
