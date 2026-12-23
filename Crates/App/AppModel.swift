import Foundation
import MusicKit
import Observation

/// Owns the pieces that live for as long as the app does.
@MainActor
@Observable
final class AppModel {
    enum Access { case unknown, ready, denied }

    private(set) var access: Access
    let source: any AlbumSource
    let player: Player
    let crate: CrateStore
    let floor: FloorStore

    init(useSampleData: Bool = LaunchOptions.useSampleData) {
        let source: any AlbumSource = useSampleData ? SampleSource() : AppleMusicSource()
        self.source = source
        player = Player(source: source)
        crate = CrateStore(recipe: .atlantaHipHop, source: source, remembers: !useSampleData)
        floor = FloorStore(source: source, remembers: !useSampleData)
        access = useSampleData ? .ready : Self.access(for: MusicAuthorization.currentStatus)
    }

    func connect() async {
        access = Self.access(for: await MusicAuthorization.request())
    }

    private static func access(for status: MusicAuthorization.Status) -> Access {
        switch status {
        case .authorized: .ready
        case .notDetermined: .unknown
        default: .denied
        }
    }
}

/// Apple Music requests don't work in the Simulator, so it always runs on sample data.
/// The other options open a particular screen for screenshots.
enum LaunchOptions {
    private static let arguments = ProcessInfo.processInfo.arguments

    static var useSampleData: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        arguments.contains("-sampleData")
        #endif
    }

    static var startsInFlip: Bool { arguments.contains("-flip") }
    static var opensAlbum: Bool { arguments.contains("-album") }

    static var firstScreen: Route? {
        if arguments.contains("-aisle") { return .aisle(.genre) }
        if startsInFlip || opensAlbum || arguments.contains("-crate") { return .recipe }
        return nil
    }
}
