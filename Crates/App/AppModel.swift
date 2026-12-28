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
    let shelf: RecipeShelf
    let floor: FloorStore
    let heard: HeardStore
    @ObservationIgnored private var diggers: [String: Digger] = [:]

    init(useSampleData: Bool = LaunchOptions.useSampleData) {
        let source: any AlbumSource = useSampleData ? SampleSource() : AppleMusicSource()
        self.source = source
        let player = Player(source: source)
        self.player = player
        shelf = RecipeShelf(source: source, remembers: !useSampleData)
        floor = FloorStore(source: source, remembers: !useSampleData)
        let heard = HeardStore(source: source, remembers: !useSampleData)
        self.heard = heard
        player.onPlayed = { heard.add($0) }
        access = useSampleData ? .ready : Self.access(for: MusicAuthorization.currentStatus)
    }

    func connect() async {
        access = Self.access(for: await MusicAuthorization.request())
    }

    /// Runs each time the app comes to the front.
    func freshen() async {
        player.catchUp()
        async let plays: Void = heard.refresh()
        // The Floor comes first; the crates written ahead of time fill quietly after it.
        await floor.restockIfNeeded()
        await shelf.fillAll()
        await plays
    }

    /// What a crate has dug up stays until the app closes, so coming back finds it again.
    func digger(for crateID: String) -> Digger {
        if let digger = diggers[crateID] { return digger }
        let digger = Digger(source: source)
        diggers[crateID] = digger
        return digger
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
    static var startsUnheard: Bool { arguments.contains("-unheard") }
    /// Starts at the last album, where Keep digging takes over.
    static var startsAtEnd: Bool { arguments.contains("-dig") }
    static var opensPlayer: Bool { arguments.contains("-player") }

    static var firstScreen: Route? {
        if arguments.contains("-aisle") { return .aisle(.genre) }
        if arguments.contains("-themes") { return .aisle(.themes) }
        if startsInFlip || opensAlbum || startsUnheard || arguments.contains("-crate") { return .recipe("atlanta-hip-hop") }
        return nil
    }
}
