import AppKit
import Darwin
import Observation

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    struct Counts: Equatable {
        var image = 0
        var video = 0
        var audio = 0
        var bytes: Int64 = 0
        var favorite = 0
    }

    enum Shot: String {
        case gallery, viewer, audio, copied, help, image
    }

    var folder: URL?
    var items: [MediaItem] = []
    var visible: [MediaItem] = []
    var byID: [String: MediaItem] = [:]
    var filter: GalleryFilter = .all
    var sort: GallerySort = .name
    var query = ""
    var selection: Set<String> = []
    var anchor: String?
    var activeID: String?
    var viewerID: String?
    var favorites: Set<String> = []
    var recentPaths: [String] = []
    var recursive = false
    var showInspector = true
    var showHelp = false
    var showAbout = false
    var scanning = false
    var truncated = false
    var lastScanMS: Double = 0
    var columnEstimate = 4
    var toast: String?
    var dropTargeted = false
    var counts = Counts()
    var zoom: CGFloat = 1
    var slideshow = false
    var scrollTarget: String?
    var focusSearchTick = 0
    var captureName: String?
    var hasOpened = false

    let playback = Playback()

    private var bootstrapped = false
    private var scanGeneration = 0
    private var toastToken = 0
    private var pendingSelect: String?
    private var watcher: DirectoryWatcher?
    private var watchArmed = Date.distantPast
    private var rescanTask: Task<Void, Never>?
    private var slideTask: Task<Void, Never>?
    private var shot: Shot?
    private var shotApplied = false

    var activeItem: MediaItem? {
        guard let activeID else { return nil }
        return byID[activeID]
    }

    var viewerItem: MediaItem? {
        guard let viewerID else { return nil }
        return byID[viewerID]
    }

    var selectedItems: [MediaItem] {
        selection.compactMap { byID[$0] }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "sort"), let value = GallerySort(rawValue: raw) {
            sort = value
        }
        recursive = defaults.bool(forKey: "recursive")
        if defaults.object(forKey: "showInspector") != nil {
            showInspector = defaults.bool(forKey: "showInspector")
        }
        favorites = Set(defaults.stringArray(forKey: "favorites") ?? [])
        recentPaths = defaults.stringArray(forKey: "recents") ?? []
        playback.onEnded = { [weak self] in
            self?.advanceAudio()
        }
    }

    func bootstrap() {
        guard !bootstrapped else { return }
        bootstrapped = true
        styleWindows()
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                AppState.shared.styleWindows()
            }
        }

        let raw = Array(CommandLine.arguments.dropFirst())
        if raw.contains("--dump") {
            dumpAndQuit()
            return
        }

        var paths: [String] = []
        var index = 0
        while index < raw.count {
            let argument = raw[index]
            if argument == "--shot" {
                if index + 1 < raw.count {
                    shot = Shot(rawValue: raw[index + 1])
                    index += 1
                }
            } else if !argument.hasPrefix("-") {
                paths.append(argument)
            }
            index += 1
        }
        if let shot {
            showInspector = true
            captureName = shot.rawValue
            try? FileManager.default.removeItem(atPath: "/tmp/sable-shot-ready")
            placeForShot()
        }

        Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !hasOpened else { return }
            if let first = paths.first {
                let expanded = (first as NSString).expandingTildeInPath
                openExternal([URL(fileURLWithPath: expanded)])
            } else if let last = UserDefaults.standard.string(forKey: "lastFolder"),
                      FileManager.default.fileExists(atPath: last) {
                openFolder(URL(fileURLWithPath: last))
            }
        }
    }

    func openExternal(_ urls: [URL]) {
        guard let first = urls.first else { return }
        let url = first.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            flash("找不到 \(url.lastPathComponent)")
            return
        }
        if isDirectory.boolValue {
            openFolder(url)
        } else {
            openFolder(url.deletingLastPathComponent(), select: url)
        }
    }

    func openFolder(_ url: URL, select: URL? = nil) {
        let folder = url.resolvingSymlinksInPath().standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            flash("打不开这个文件夹")
            return
        }
        self.folder = folder
        hasOpened = true
        closeViewer()
        selection = []
        activeID = nil
        anchor = nil
        UserDefaults.standard.set(folder.path, forKey: "lastFolder")
        pushRecent(folder.path)
        styleWindows()
        watch(folder)
        if let select {
            pendingSelect = select.resolvingSymlinksInPath().standardizedFileURL.path
        }
        Task { await scan() }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "打开"
        panel.message = "选择一个文件夹。Sable 只看里面的图片、视频和音乐。"
        panel.directoryURL = folder
        if panel.runModal() == .OK, let url = panel.url {
            openFolder(url)
        }
    }

    func scan() async {
        guard let folder else { return }
        scanGeneration += 1
        let generation = scanGeneration
        let recursive = self.recursive
        scanning = true
        let started = CFAbsoluteTimeGetCurrent()
        let result = await Task.detached(priority: .userInitiated) {
            Scan.collect(root: folder, recursive: recursive)
        }.value
        guard generation == scanGeneration else { return }
        replaceItems(result, milliseconds: (CFAbsoluteTimeGetCurrent() - started) * 1000)
        scanning = false
    }

    func setRecursive(_ value: Bool) {
        guard recursive != value else { return }
        recursive = value
        UserDefaults.standard.set(value, forKey: "recursive")
        Task { await scan() }
    }

    func setSort(_ value: GallerySort) {
        sort = value
        UserDefaults.standard.set(value.rawValue, forKey: "sort")
        recompute()
    }

    func setFilter(_ value: GalleryFilter) {
        filter = value
        recompute()
    }

    func recompute() {
        var list = items
        switch filter {
        case .all:
            break
        case .image:
            list.removeAll { $0.kind != .image }
        case .video:
            list.removeAll { $0.kind != .video }
        case .audio:
            list.removeAll { $0.kind != .audio }
        case .favorite:
            list.removeAll { !favorites.contains($0.id) }
        }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            list.removeAll { !$0.name.localizedStandardContains(needle) }
        }
        switch sort {
        case .name:
            list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .date:
            list.sort { $0.modified > $1.modified }
        case .size:
            list.sort { $0.byteSize > $1.byteSize }
        case .kind:
            list.sort {
                if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        visible = list
    }

    func click(_ item: MediaItem) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift), let anchor, let ids = range(from: anchor, to: item.id) {
            selection = Set(ids)
            activeID = item.id
            return
        }
        if flags.contains(.command) {
            if selection.contains(item.id) {
                selection.remove(item.id)
            } else {
                selection.insert(item.id)
            }
            activeID = item.id
            self.anchor = item.id
            return
        }
        selectSingle(item)
    }

    func selectSingle(_ item: MediaItem) {
        selection = [item.id]
        activeID = item.id
        anchor = item.id
    }

    func move(_ delta: Int) {
        guard !visible.isEmpty else { return }
        let next: Int
        if let activeID, let current = visible.firstIndex(where: { $0.id == activeID }) {
            next = min(max(0, current + delta), visible.count - 1)
        } else {
            next = delta >= 0 ? 0 : visible.count - 1
        }
        let item = visible[next]
        selectSingle(item)
        scrollTarget = item.id
    }

    func show(_ item: MediaItem) {
        selectSingle(item)
        if item.kind == .audio {
            viewerID = nil
            zoom = 1
            setSlideshow(false)
            if playback.mode == .video { playback.pause() }
            playback.playAudio(item)
            return
        }
        if item.kind != .video, playback.mode == .video {
            playback.pause()
        }
        zoom = 1
        viewerID = item.id
    }

    func openViewer(_ item: MediaItem? = nil) {
        let target = item ?? activeItem ?? visible.first
        guard let target else { return }
        show(target)
    }

    func closeViewer() {
        setSlideshow(false)
        zoom = 1
        viewerID = nil
        if playback.mode == .video {
            playback.pause()
        }
    }

    func quickLook() {
        if viewerID != nil {
            closeViewer()
            return
        }
        guard let item = activeItem ?? visible.first else { return }
        if item.kind == .audio {
            selectSingle(item)
            playback.playAudio(item)
        } else {
            show(item)
        }
    }

    func stepViewer(_ delta: Int, imagesOnly: Bool = false) {
        var list = visible
        if imagesOnly { list.removeAll { $0.kind != .image } }
        guard let id = viewerID, let index = list.firstIndex(where: { $0.id == id }) else { return }
        let next = index + delta
        guard list.indices.contains(next) else { return }
        show(list[next])
    }

    func toggleFavorite(_ explicit: MediaItem? = nil) {
        let targets = explicit.map { [$0] } ?? selectedItems
        guard !targets.isEmpty else { return }
        let turnOff = targets.allSatisfy { favorites.contains($0.id) }
        for target in targets {
            if turnOff {
                favorites.remove(target.id)
            } else {
                favorites.insert(target.id)
            }
        }
        UserDefaults.standard.set(Array(favorites), forKey: "favorites")
        counts.favorite = items.reduce(into: 0) { partial, item in
            if favorites.contains(item.id) { partial += 1 }
        }
        if filter == .favorite { recompute() }
        flash(turnOff ? "已取消收藏" : "已收藏")
    }

    func toggleInspector() {
        showInspector.toggle()
        UserDefaults.standard.set(showInspector, forKey: "showInspector")
    }

    func requestSearch() {
        focusSearchTick += 1
    }

    func stepRecent(_ delta: Int) {
        guard let folder else { return }
        let paths = recentPaths.filter { FileManager.default.fileExists(atPath: $0) }
        guard let index = paths.firstIndex(of: folder.path) else { return }
        let next = index + delta
        guard paths.indices.contains(next) else { return }
        openFolder(URL(fileURLWithPath: paths[next]))
    }

    func audioQueue() -> [MediaItem] {
        var list = items.filter { $0.kind == .audio }
        switch sort {
        case .name:
            list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .date:
            list.sort { $0.modified > $1.modified }
        case .size:
            list.sort { $0.byteSize > $1.byteSize }
        case .kind:
            list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return list
    }

    func stepAudio(_ delta: Int) {
        let queue = audioQueue()
        guard !queue.isEmpty else { return }
        let index = playback.itemID.flatMap { id in queue.firstIndex { $0.id == id } } ?? -1
        let next = min(max(0, index + delta), queue.count - 1)
        let item = queue[next]
        if playback.itemID == item.id, playback.mode == .audio { return }
        selectSingle(item)
        playback.playAudio(item)
    }

    func advanceAudio() {
        guard playback.mode == .audio else { return }
        let queue = audioQueue()
        guard let id = playback.itemID, let index = queue.firstIndex(where: { $0.id == id }) else { return }
        let next = index + 1
        guard queue.indices.contains(next) else { return }
        let item = queue[next]
        selectSingle(item)
        playback.playAudio(item)
    }

    func setSlideshow(_ on: Bool) {
        slideshow = on
        slideTask?.cancel()
        slideTask = nil
        guard on else { return }
        slideTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_800_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                let before = self.viewerID
                self.stepViewer(1, imagesOnly: true)
                if self.viewerID == before || self.viewerID == nil {
                    self.setSlideshow(false)
                    return
                }
            }
        }
    }

    func targetItems(preferring item: MediaItem? = nil) -> [MediaItem] {
        if let item {
            if selection.contains(item.id), !selectedItems.isEmpty { return selectedItems }
            return [item]
        }
        if !selectedItems.isEmpty { return selectedItems }
        if let activeItem { return [activeItem] }
        return []
    }

    func copyPaths(of item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        guard !targets.isEmpty else { flash("先选中一个文件"); return }
        Clip.write(targets.map(\.url.path).joined(separator: "\n"))
        flash(targets.count == 1 ? "已复制路径" : "已复制 \(targets.count) 条路径")
    }

    func copyRelative(of item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        guard !targets.isEmpty else { flash("先选中一个文件"); return }
        let text = targets.map { Format.relative(url: $0.url, root: folder) }.joined(separator: "\n")
        Clip.write(text)
        flash("已复制相对路径")
    }

    func copyShell(of item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        guard !targets.isEmpty else { flash("先选中一个文件"); return }
        Clip.write(targets.map { Format.shell($0.url.path) }.joined(separator: " "))
        flash("已复制终端路径")
    }

    func copyNames(of item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        guard !targets.isEmpty else { flash("先选中一个文件"); return }
        Clip.write(targets.map(\.name).joined(separator: "\n"))
        flash("已复制文件名")
    }

    func copyFiles(of item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        guard !targets.isEmpty else { flash("先选中一个文件"); return }
        flash(Clip.files(targets))
    }

    func copyImages(of item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        guard !targets.isEmpty else { flash("先选中一个文件"); return }
        flash(Clip.images(targets))
    }

    func copyInfo(of item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        guard !targets.isEmpty else { flash("先选中一个文件"); return }
        let formatter = ISO8601DateFormatter()
        let infos = targets.map { item in
            ExportInfo(
                name: item.name,
                path: item.url.path,
                relativePath: Format.relative(url: item.url, root: folder),
                kind: item.kind.label,
                bytes: item.byteSize,
                modified: formatter.string(from: item.modified)
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data: Data?
        if let only = infos.first, infos.count == 1 {
            data = try? encoder.encode(only)
        } else {
            data = try? encoder.encode(infos)
        }
        guard let data, let text = String(data: data, encoding: .utf8) else { return }
        Clip.write(text)
        flash("已复制信息")
    }

    func copyFolderPath() {
        guard let folder else { return }
        Clip.write(folder.path)
        flash("已复制文件夹路径")
    }

    func smartCopy() {
        if Self.isTyping {
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            return
        }
        copyFiles()
    }

    func smartSelectAll() {
        if Self.isTyping {
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            return
        }
        selection = Set(visible.map(\.id))
        if activeID == nil { activeID = visible.first?.id }
    }

    func reveal(_ item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        if targets.isEmpty {
            if let folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url))
    }

    func openDefault(_ item: MediaItem? = nil) {
        let targets = targetItems(preferring: item)
        guard !targets.isEmpty else { return }
        if targets.count > 8 { flash("一次最多打开 8 个") }
        for target in targets.prefix(8) {
            NSWorkspace.shared.open(target.url)
        }
    }

    func flash(_ text: String) {
        toastToken += 1
        let token = toastToken
        toast = text
        if shot != nil { return }
        Task {
            try? await Task.sleep(nanoseconds: 1_450_000_000)
            if toastToken == token { toast = nil }
        }
    }

    func handlePlainKey(_ event: NSEvent) -> Bool {
        if event.isARepeat {
            let arrows: Set<UInt16> = [123, 124, 125, 126, 116, 121]
            if !arrows.contains(event.keyCode) { return true }
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let commandOnly = flags.contains(.command)
            && !flags.contains(.shift)
            && !flags.contains(.option)
            && !flags.contains(.control)
        if commandOnly, event.charactersIgnoringModifiers?.lowercased() == "a" {
            smartSelectAll()
            return true
        }
        if showHelp || showAbout {
            if event.keyCode == 53 {
                showHelp = false
                showAbout = false
            }
            return true
        }
        switch event.keyCode {
        case 53:
            if viewerID != nil {
                closeViewer()
            } else if !query.isEmpty {
                query = ""
                recompute()
            } else {
                selection = []
                activeID = nil
            }
            return true
        case 49:
            quickLook()
            return true
        case 36, 76:
            openViewer()
            return true
        case 123:
            if viewerID != nil { stepViewer(-1) } else { move(-1) }
            return true
        case 124:
            if viewerID != nil { stepViewer(1) } else { move(1) }
            return true
        case 125:
            if viewerID != nil { stepViewer(1) } else { move(columnEstimate) }
            return true
        case 126:
            if viewerID != nil { stepViewer(-1) } else { move(-columnEstimate) }
            return true
        case 116:
            move(-max(1, columnEstimate) * 3)
            return true
        case 121:
            move(max(1, columnEstimate) * 3)
            return true
        case 115:
            if let first = visible.first {
                selectSingle(first)
                scrollTarget = first.id
            }
            return true
        case 119:
            if let last = visible.last {
                selectSingle(last)
                scrollTarget = last.id
            }
            return true
        default:
            break
        }
        guard let raw = event.charactersIgnoringModifiers, raw.count == 1 else { return false }
        switch raw {
        case "?":
            showHelp.toggle()
            return true
        case "/":
            requestSearch()
            return true
        case "f", "F":
            guard viewerID != nil else { return false }
            setSlideshow(!slideshow)
            flash(slideshow ? "幻灯片开始" : "幻灯片结束")
            return true
        case "i", "I":
            toggleInspector()
            return true
        case "s", "S":
            toggleFavorite()
            return true
        case "m", "M":
            playback.toggleMute()
            flash(playback.muted ? "已静音" : "已恢复声音")
            return true
        case "+", "=":
            guard viewerID != nil else { return false }
            zoom = min(6, zoom + 0.25)
            return true
        case "-", "_":
            guard viewerID != nil else { return false }
            zoom = max(1, zoom - 0.25)
            return true
        case "0":
            zoom = 1
            return true
        case "[":
            stepRecent(-1)
            return true
        case "]":
            stepRecent(1)
            return true
        default:
            return false
        }
    }

    func styleWindows() {
        let title = folder?.lastPathComponent ?? "Sable"
        for window in NSApp.windows where window.canBecomeMain || window.isVisible {
            window.title = title
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.backgroundColor = Palette.nsBg
            window.isMovableByWindowBackground = true
            window.isOpaque = true
            window.tabbingMode = .disallowed
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
        }
    }

    static var isTyping: Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        if responder is NSTextView { return true }
        return false
    }

    private func replaceItems(_ result: ScanResult, milliseconds: Double) {
        items = result.items
        truncated = result.truncated
        lastScanMS = milliseconds
        var map: [String: MediaItem] = [:]
        map.reserveCapacity(result.items.count)
        var image = 0
        var video = 0
        var audio = 0
        var bytes: Int64 = 0
        var favorite = 0
        for item in result.items {
            map[item.id] = item
            bytes += item.byteSize
            switch item.kind {
            case .image: image += 1
            case .video: video += 1
            case .audio: audio += 1
            }
            if favorites.contains(item.id) { favorite += 1 }
        }
        byID = map
        counts = Counts(image: image, video: video, audio: audio, bytes: bytes, favorite: favorite)
        recompute()
        selection = selection.filter { map[$0] != nil }
        if let activeID, map[activeID] == nil { self.activeID = nil }
        if let viewerID, map[viewerID] == nil { self.viewerID = nil }
        if let pendingSelect, let item = map[pendingSelect] {
            selectSingle(item)
            self.pendingSelect = nil
        }
        applyShotIfNeeded()
    }

    private func range(from: String, to: String) -> [String]? {
        guard let start = visible.firstIndex(where: { $0.id == from }),
              let end = visible.firstIndex(where: { $0.id == to })
        else { return nil }
        let lower = min(start, end)
        let upper = max(start, end)
        return visible[lower...upper].map(\.id)
    }

    private func pushRecent(_ path: String) {
        recentPaths.removeAll { $0 == path }
        recentPaths.insert(path, at: 0)
        if recentPaths.count > 8 { recentPaths = Array(recentPaths.prefix(8)) }
        UserDefaults.standard.set(recentPaths, forKey: "recents")
    }

    private func watch(_ url: URL) {
        watcher?.stop()
        let watcher = DirectoryWatcher()
        watchArmed = Date().addingTimeInterval(0.8)
        watcher.onChange = {
            Task { @MainActor in
                AppState.shared.scheduleRescan()
            }
        }
        watcher.start(url: url)
        self.watcher = watcher
    }

    private func scheduleRescan() {
        guard Date() > watchArmed else { return }
        rescanTask?.cancel()
        rescanTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await scan()
        }
    }

    private func applyShotIfNeeded() {
        guard let shot, !shotApplied else { return }
        shotApplied = true
        showInspector = shot != .help
        switch shot {
        case .gallery:
            if let first = visible.first { selectSingle(first) }
        case .viewer:
            if let image = visible.first(where: { $0.kind == .image }) { show(image) }
        case .audio:
            if let audio = visible.first(where: { $0.kind == .audio }) {
                selectSingle(audio)
                playback.playAudio(audio)
            }
        case .copied:
            if let first = visible.first {
                selectSingle(first)
                copyPaths()
            }
        case .image:
            if let image = visible.first(where: { $0.kind == .image }) {
                selectSingle(image)
                copyImages()
            }
        case .help:
            if let first = visible.first { selectSingle(first) }
            showHelp = true
        }
    }

    private func placeForShot() {
        Task {
            for _ in 0..<30 {
                if let window = NSApp.windows.first(where: { $0.isVisible || $0.canBecomeMain }) {
                    NSApp.activate()
                    window.makeKeyAndOrderFront(nil)
                    let screen = window.screen ?? NSScreen.main
                    if let visible = screen?.visibleFrame {
                        let width = min(1440, visible.width - 32)
                        let height = min(900, visible.height - 32)
                        window.setFrame(NSRect(
                            x: visible.midX - width / 2,
                            y: visible.midY - height / 2,
                            width: width,
                            height: height
                        ), display: true)
                    }
                    styleWindows()
                    return
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
        }
    }

    private func dumpAndQuit() {
        let args = CommandLine.arguments.dropFirst().filter { $0 != "--dump" && !$0.hasPrefix("-") }
        let path = args.first ?? FileManager.default.currentDirectoryPath
        let expanded = (path as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        let started = CFAbsoluteTimeGetCurrent()
        let result = Scan.collect(root: url, recursive: false)
        let ms = (CFAbsoluteTimeGetCurrent() - started) * 1000
        let images = result.items.filter { $0.kind == .image }.count
        let videos = result.items.filter { $0.kind == .video }.count
        let audio = result.items.filter { $0.kind == .audio }.count
        let line = "count=\(result.items.count) images=\(images) videos=\(videos) audio=\(audio) truncated=\(result.truncated) ms=\(String(format: "%.1f", ms))\n"
        FileHandle.standardOutput.write(Data(line.utf8))
        exit(0)
    }
}

final class DirectoryWatcher: @unchecked Sendable {
    private var source: DispatchSourceFileSystemObject?
    var onChange: (@Sendable () -> Void)?

    func start(url: URL) {
        stop()
        let fd = url.withUnsafeFileSystemRepresentation { pointer -> Int32 in
            guard let pointer else { return -1 }
            return Darwin.open(pointer, O_EVTONLY)
        }
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.onChange?()
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
    }
}
