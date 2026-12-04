import AVFoundation
import CoreMedia
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum MediaKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case image, video, audio

    var id: String { rawValue }

    var label: String {
        switch self {
        case .image: "图片"
        case .video: "视频"
        case .audio: "音乐"
        }
    }

    static func detect(url: URL, type: UTType?) -> MediaKind? {
        if let type {
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
            if type.conforms(to: .audio) { return .audio }
        }
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "tif", "tiff", "bmp", "avif", "ico", "jxl", "jp2", "dng", "cr2", "nef", "arw", "raf":
            return .image
        case "mp4", "mov", "m4v", "avi", "mkv", "webm", "mpg", "mpeg", "ts", "m2ts":
            return .video
        case "mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf", "ogg", "opus":
            return .audio
        default:
            return nil
        }
    }
}

enum GalleryFilter: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all, image, video, audio, favorite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "全部"
        case .image: "图片"
        case .video: "视频"
        case .audio: "音乐"
        case .favorite: "收藏"
        }
    }
}

enum GallerySort: String, CaseIterable, Identifiable, Hashable, Sendable {
    case name, date, size, kind

    var id: String { rawValue }

    var title: String {
        switch self {
        case .name: "名称"
        case .date: "最新"
        case .size: "最大"
        case .kind: "类型"
        }
    }
}

struct MediaItem: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let kind: MediaKind
    let byteSize: Int64
    let modified: Date

    var id: String { url.path }
    var parentName: String { url.deletingLastPathComponent().lastPathComponent }

    var thumbKey: String {
        let stamp = Int64(modified.timeIntervalSince1970.rounded())
        return "\(Hash64.fnv(url.path))-\(byteSize)-\(stamp)"
    }
}

enum Hash64 {
    static func fnv(_ string: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }
}

struct ScanResult: Sendable {
    var items: [MediaItem]
    var truncated: Bool
}

enum Scan {
    nonisolated static func collect(root: URL, recursive: Bool) -> ScanResult {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isDirectoryKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .contentTypeKey,
            .localizedNameKey,
        ]
        var options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
        if !recursive {
            options.insert(.skipsSubdirectoryDescendants)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: options
        ) else {
            return ScanResult(items: [], truncated: false)
        }

        let skipNames: Set<String> = ["node_modules", ".git", ".build", "DerivedData", "Pods"]
        var items: [MediaItem] = []
        var truncated = false
        while let url = enumerator.nextObject() as? URL {
            if items.count >= 20_000 {
                truncated = true
                break
            }
            let name = url.lastPathComponent
            if skipNames.contains(name) {
                enumerator.skipDescendants()
                continue
            }
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else { continue }
            guard let kind = MediaKind.detect(url: url, type: values.contentType) else { continue }
            items.append(MediaItem(
                url: url,
                name: values.localizedName ?? name,
                kind: kind,
                byteSize: Int64(values.fileSize ?? 0),
                modified: values.contentModificationDate ?? .distantPast
            ))
        }
        return ScanResult(items: items, truncated: truncated)
    }
}

enum Format {
    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    static func milliseconds(_ value: Double) -> String {
        if value < 1 { return "<1 ms" }
        if value < 10 { return String(format: "%.1f ms", value) }
        if value < 1000 { return String(format: "%.0f ms", value) }
        return String(format: "%.1f s", value / 1000)
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func relative(url: URL, root: URL?) -> String {
        guard let root else { return url.path }
        var base = root.resolvingSymlinksInPath().path
        if !base.hasSuffix("/") { base += "/" }
        let path = url.resolvingSymlinksInPath().path
        if path.hasPrefix(base) { return String(path.dropFirst(base.count)) }
        return url.lastPathComponent
    }

    static func shell(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func exifDate(_ raw: String) -> String {
        let pieces = raw.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let date = pieces.first else { return raw }
        let bits = date.split(separator: ":")
        guard bits.count == 3 else { return raw }
        let day = bits.joined(separator: "-")
        if pieces.count > 1 { return "\(day) \(pieces[1])" }
        return String(day)
    }

    static func when(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}

struct Details: Equatable, Sendable {
    var width: Int?
    var height: Int?
    var duration: Double?
    var codec: String?
    var captured: String?
    var sampleRate: Int?
    var channels: Int?

    static let empty = Details()

    var pixelLabel: String? {
        guard let width, let height, width > 0, height > 0 else { return nil }
        return "\(width) × \(height)"
    }
}

enum MetaLoader {
    nonisolated static func load(_ item: MediaItem) async -> Details {
        switch item.kind {
        case .image:
            return imageDetails(item.url)
        case .video:
            return await movieDetails(item.url)
        case .audio:
            return await soundDetails(item.url)
        }
    }

    nonisolated static func imageDetails(_ url: URL) -> Details {
        var details = Details()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return details }
        details.width = intValue(props[kCGImagePropertyPixelWidth as String])
        details.height = intValue(props[kCGImagePropertyPixelHeight as String])
        if let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any],
           let raw = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String {
            details.captured = Format.exifDate(raw)
        }
        return details
    }

    nonisolated static func movieDetails(_ url: URL) async -> Details {
        var details = Details()
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        if let duration = try? await asset.load(.duration) {
            let seconds = duration.seconds
            if seconds.isFinite, seconds > 0 { details.duration = seconds }
        }
        if let track = try? await asset.loadTracks(withMediaType: .video).first {
            if let size = try? await track.load(.naturalSize) {
                let transform = (try? await track.load(.preferredTransform)) ?? .identity
                let rect = CGRect(origin: .zero, size: size).applying(transform)
                details.width = Int(abs(rect.width).rounded())
                details.height = Int(abs(rect.height).rounded())
            }
            if let descriptions = try? await track.load(.formatDescriptions),
               let description = descriptions.first {
                let code = fourCC(CMFormatDescriptionGetMediaSubType(description))
                if !code.isEmpty { details.codec = code }
            }
        }
        return details
    }

    nonisolated static func soundDetails(_ url: URL) async -> Details {
        var details = Details()
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        if let duration = try? await asset.load(.duration) {
            let seconds = duration.seconds
            if seconds.isFinite, seconds > 0 { details.duration = seconds }
        }
        if let file = try? AVAudioFile(forReading: url) {
            details.sampleRate = Int(file.fileFormat.sampleRate.rounded())
            details.channels = Int(file.fileFormat.channelCount)
        }
        return details
    }

    nonisolated private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    nonisolated private static func fourCC(_ code: FourCharCode) -> String {
        let bytes = [
            UInt8((code >> 24) & 0xff),
            UInt8((code >> 16) & 0xff),
            UInt8((code >> 8) & 0xff),
            UInt8(code & 0xff),
        ].map { ($0 >= 32 && $0 < 127) ? $0 : UInt8(ascii: "?") }
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }
}

enum BundleInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    static var sizeLabel: String {
        let root = Bundle.main.bundleURL
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return "" }
        var total: Int64 = 0
        while let url = enumerator.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return Format.bytes(total)
    }
}

struct ExportInfo: Codable {
    var name: String
    var path: String
    var relativePath: String
    var kind: String
    var bytes: Int64
    var modified: String
}
