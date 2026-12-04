import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum StillImage {
    nonisolated static func isAnimated(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return false
        }
        return CGImageSourceGetCount(source) > 1
    }

    nonisolated static func bitmap(url: URL, maxPixel: CGFloat) -> Data? {
        guard let image = thumbnail(url: url, maxPixel: maxPixel) else { return nil }
        return encode(image, preferPNG: imageHasAlpha(image))
    }

    nonisolated static func thumbnail(url: URL, maxPixel: CGFloat) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    nonisolated static func jpeg(_ image: CGImage, quality: CGFloat) -> Data? {
        encode(image, preferPNG: false, quality: quality)
    }

    nonisolated private static func encode(_ image: CGImage, preferPNG: Bool, quality: CGFloat = 0.84) -> Data? {
        let data = NSMutableData()
        let type = preferPNG ? UTType.png.identifier : UTType.jpeg.identifier
        guard let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil) else { return nil }
        var options: [CFString: Any] = [:]
        if !preferPNG {
            options[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    nonisolated private static func imageHasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        default:
            return true
        }
    }
}

enum Render {
    nonisolated static func thumbnailJPEG(_ item: MediaItem) -> Data? {
        switch item.kind {
        case .image:
            guard let image = StillImage.thumbnail(url: item.url, maxPixel: 512) else { return nil }
            return StillImage.jpeg(image, quality: 0.72)
        case .video:
            return videoPoster(item.url)
        case .audio:
            return nil
        }
    }

    nonisolated static func videoPoster(_ url: URL) -> Data? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        let scale = CMTimeScale(600)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1.5, preferredTimescale: scale)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1.5, preferredTimescale: scale)
        for second in [0.35, 1.0, 0] as [Double] {
            let time = CMTime(seconds: second, preferredTimescale: scale)
            if let image = try? generator.copyCGImage(at: time, actualTime: nil) {
                return StillImage.jpeg(image, quality: 0.7)
            }
        }
        return nil
    }
}

enum DiskCache {
    static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("Sable/thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    nonisolated static func read(_ key: String) -> Data? {
        try? Data(contentsOf: directory.appendingPathComponent(key + ".jpg"), options: .mappedIfSafe)
    }

    nonisolated static func write(_ key: String, _ data: Data) {
        try? data.write(to: directory.appendingPathComponent(key + ".jpg"), options: .atomic)
    }
}

actor Gate {
    private var permits: Int

    init(_ count: Int) {
        permits = count
    }

    func enter() async -> Bool {
        while true {
            if Task.isCancelled { return false }
            if permits > 0 {
                permits -= 1
                return true
            }
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
    }

    func leave() {
        permits += 1
    }
}

actor Thumbnails {
    static let shared = Thumbnails()

    private let gate = Gate(3)
    private var memo: [String: Data] = [:]
    private var order: [String] = []
    private var displayMemo: [String: Data] = [:]
    private var displayOrder: [String] = []
    private var inflight: [String: Task<Data?, Never>] = [:]

    func data(for item: MediaItem) async -> Data? {
        let key = item.thumbKey
        if let hit = memo[key] { return hit }
        if let existing = inflight[key] { return await existing.value }

        let task = Task.detached(priority: .utility) { [gate] () -> Data? in
            if let disk = DiskCache.read(key) {
                await Thumbnails.shared.rememberThumb(key, disk)
                return disk
            }
            guard await gate.enter() else { return nil }
            let value = Render.thumbnailJPEG(item)
            await gate.leave()
            if let value {
                DiskCache.write(key, value)
                await Thumbnails.shared.rememberThumb(key, value)
            }
            return value
        }
        inflight[key] = task
        defer { inflight[key] = nil }
        return await task.value
    }

    func display(url: URL, maxPixel: CGFloat) async -> Data? {
        let key = "full-\(Hash64.fnv(url.path))-\(Int(maxPixel))"
        if let hit = displayMemo[key] { return hit }
        if let existing = inflight[key] { return await existing.value }
        let task = Task.detached(priority: .userInitiated) { () -> Data? in
            let value = StillImage.bitmap(url: url, maxPixel: maxPixel)
            if let value {
                await Thumbnails.shared.rememberDisplay(key, value)
            }
            return value
        }
        inflight[key] = task
        defer { inflight[key] = nil }
        return await task.value
    }

    func rememberThumb(_ key: String, _ data: Data) {
        if memo[key] == nil { order.append(key) }
        memo[key] = data
        while order.count > 200 {
            memo.removeValue(forKey: order.removeFirst())
        }
    }

    func rememberDisplay(_ key: String, _ data: Data) {
        if displayMemo[key] == nil { displayOrder.append(key) }
        displayMemo[key] = data
        while displayOrder.count > 8 {
            displayMemo.removeValue(forKey: displayOrder.removeFirst())
        }
    }
}
