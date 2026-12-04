import AppKit

@MainActor
enum Clip {
    static func write(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        tap()
    }

    static func files(_ items: [MediaItem]) -> String {
        let urls = items.map { $0.url as NSURL }
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects(urls)
        tap()
        return items.count == 1 ? "已复制文件" : "已复制 \(items.count) 个文件"
    }

    static func images(_ items: [MediaItem]) -> String {
        let pictures = items.filter { $0.kind == .image }
        guard !pictures.isEmpty else { return "没有可复制的图片" }
        if pictures.contains(where: { $0.byteSize > 80 * 1024 * 1024 }) {
            _ = files(pictures)
            return "图片很大，已改为复制文件"
        }
        let images = pictures.compactMap { NSImage(contentsOf: $0.url) }
        guard !images.isEmpty else { return "读不出这张图片" }
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects(images)
        tap()
        return images.count == 1 ? "已复制图片" : "已复制 \(images.count) 张图片"
    }

    private static func tap() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
