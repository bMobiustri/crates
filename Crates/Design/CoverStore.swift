import ImageIO
import UIKit

enum CoverSize: Int, CaseIterable, Comparable, Sendable {
    case thumb = 160, wall = 600, hero = 1200

    static func < (a: CoverSize, b: CoverSize) -> Bool { a.rawValue < b.rawValue }
}

/// Fetches, shrinks and remembers cover art. Decoding happens off the main thread, so scrolling stays smooth.
final class CoverStore: @unchecked Sendable {
    static let shared = CoverStore()

    private let memory = NSCache<NSString, UIImage>()
    private let folder = URL.cachesDirectory.appending(path: "Covers")
    private let session: URLSession
    private let lock = NSLock()
    private var running: [String: Task<UIImage?, Never>] = [:]

    private init() {
        memory.totalCostLimit = 250 * 1024 * 1024
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 8
        session = URLSession(configuration: configuration)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// The sharpest copy already in memory, no bigger than asked.
    func bestInMemory(_ album: CrateAlbum, upTo size: CoverSize) -> UIImage? {
        for candidate in CoverSize.allCases.reversed() where candidate <= size {
            if let image = memory.object(forKey: key(album, candidate) as NSString) { return image }
        }
        return nil
    }

    func image(for album: CrateAlbum, size: CoverSize) async -> UIImage? {
        let key = key(album, size)
        if let image = memory.object(forKey: key as NSString) { return image }
        guard let url = Self.address(album.artwork, size: size) else { return nil }
        return await task(key: key, url: url, size: size).value
    }

    /// Gets covers ready before they're on screen.
    func prefetch(_ albums: some Sequence<CrateAlbum>, size: CoverSize) {
        for album in albums {
            let key = key(album, size)
            guard memory.object(forKey: key as NSString) == nil,
                  let url = Self.address(album.artwork, size: size) else { continue }
            _ = task(key: key, url: url, size: size)
        }
    }

    static func address(_ template: String?, size: CoverSize) -> URL? {
        guard let template else { return nil }
        return URL(string: template
            .replacingOccurrences(of: "{w}", with: String(size.rawValue))
            .replacingOccurrences(of: "{h}", with: String(size.rawValue)))
    }

    private func key(_ album: CrateAlbum, _ size: CoverSize) -> String { "\(album.id)-\(size.rawValue)" }

    /// One fetch per cover, however many views ask for it.
    private func task(key: String, url: URL, size: CoverSize) -> Task<UIImage?, Never> {
        lock.lock()
        defer { lock.unlock() }
        if let task = running[key] { return task }
        let task = Task.detached(priority: .userInitiated) { [self] in
            let image = await load(key: key, url: url, size: size)
            if let image {
                let pixels = image.size.width * image.scale * image.size.height * image.scale
                memory.setObject(image, forKey: key as NSString, cost: Int(pixels) * 4)
            }
            finish(key)
            return image
        }
        running[key] = task
        return task
    }

    private func finish(_ key: String) {
        lock.withLock { running[key] = nil }
    }

    private func load(key: String, url: URL, size: CoverSize) async -> UIImage? {
        let file = folder.appending(path: key + ".jpg")
        if let data = try? Data(contentsOf: file), let image = Self.decode(data, size: size) { return image }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = Self.decode(data, size: size) else { return nil }
        try? data.write(to: file, options: .atomic)
        return image
    }

    private static func decode(_ data: Data, size: CoverSize) -> UIImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: size.rawValue,
        ] as [CFString: Any] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image)
    }
}
