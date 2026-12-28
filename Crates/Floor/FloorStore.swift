import Foundation
import Observation

/// Keeps the Floor's crates. They open from the last saved copy and refresh in the background.
@MainActor
@Observable
final class FloorStore {
    private struct Saved: Codable { var version: Int; var stocked: Date; var crates: [Crate] }

    private(set) var crates: [Crate] = []
    private(set) var featured: [Crate] = []
    private(set) var isStocking = false
    private(set) var couldNotStock = false

    /// Told whenever the crates change.
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var stocked: Date?
    @ObservationIgnored private let source: any AlbumSource
    @ObservationIgnored private let file: URL?
    private static let version = 4
    private static let refreshAfter: TimeInterval = 12 * 60 * 60

    init(source: any AlbumSource, remembers: Bool) {
        self.source = source
        file = remembers ? URL.applicationSupportDirectory.appending(path: "Crates/floor.json") : nil
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(Saved.self, from: data), saved.version <= Self.version {
            // An older copy is still good to look at while it's replaced.
            if saved.version == Self.version { stocked = saved.stocked }
            // Genres were split differently before.
            show(saved.version < 4 ? saved.crates.filter { $0.aisle != .genre || $0.name == $0.section } : saved.crates)
        }
    }

    func crates(in aisle: Aisle) -> [Crate] { crates.filter { $0.aisle == aisle } }

    func restockIfNeeded() async {
        if let stocked, Date.now.timeIntervalSince(stocked) < Self.refreshAfter { return }
        guard !isStocking else { return }
        isStocking = true
        defer { isStocking = false }

        // The very first time, crates appear as they're ready. After that, the old ones stay until all are new.
        let isFirst = crates.isEmpty
        let pools = await source.pools { [weak self] soFar in
            guard isFirst else { return }
            let ready = Stocking.crates(from: soFar)
            await self?.show(ready)
        }
        let fresh = await Task.detached { Stocking.crates(from: pools) }.value
        // Without charts the connection was probably down. Keep what we had and try again next time.
        guard !pools.charts.isEmpty, !fresh.isEmpty else {
            couldNotStock = crates.isEmpty
            return
        }
        couldNotStock = false
        show(fresh)
        stocked = .now
        await save()
    }

    private func show(_ crates: [Crate]) {
        self.crates = crates
        featured = Stocking.featured(from: crates)
        onChange()
    }

    private func save() async {
        guard let file, let stocked else { return }
        let saved = Saved(version: Self.version, stocked: stocked, crates: crates)
        await Task.detached {
            guard let data = try? JSONEncoder().encode(saved) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }.value
    }
}
