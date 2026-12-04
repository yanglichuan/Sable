import AppKit
import CoreGraphics
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Bindable var app: AppState
    @FocusState private var searchFocused: Bool
    @State private var keyMonitor: Any?
    @State private var scrollMonitor: Any?

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            if app.folder == nil {
                WelcomeView(app: app)
            } else {
                HStack(spacing: 0) {
                    Sidebar(app: app)
                        .frame(width: 248)
                    Rectangle().fill(Palette.line).frame(width: 1)
                    VStack(spacing: 0) {
                        TopBar(app: app, searchFocused: $searchFocused)
                        Rectangle().fill(Palette.line).frame(height: 1)
                        GalleryView(app: app)
                        if app.playback.mode == .audio {
                            PlayerDock(app: app)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if app.showInspector {
                        Rectangle().fill(Palette.line).frame(width: 1)
                        Inspector(app: app)
                            .frame(width: 292)
                    }
                }
            }
            if let item = app.viewerItem {
                Viewer(app: app, item: item)
            }
            if app.showHelp {
                HelpOverlay(app: app)
            }
            if app.showAbout {
                AboutOverlay(app: app)
            }
            if let toast = app.toast {
                ToastView(text: toast)
            }
            if app.dropTargeted {
                DropOverlay()
            }
        }
        .background {
            SnapshotAnchor(name: app.captureName)
        }
        .preferredColorScheme(.dark)
        .tint(Palette.brass)
        .onAppear(perform: installMonitors)
        .onDisappear(perform: removeMonitors)
        .onChange(of: app.focusSearchTick) { _, _ in
            searchFocused = true
        }
        .onChange(of: app.query) { _, _ in
            app.recompute()
        }
        .onDrop(of: [.fileURL], isTargeted: $app.dropTargeted) { providers in
            acceptDrop(providers)
        }
    }

    private func installMonitors() {
        app.styleWindows()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if AppState.isTyping { return event }
            let swallow = MainActor.assumeIsolated {
                AppState.shared.handlePlainKey(event)
            }
            return swallow ? nil : event
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            let flags = event.modifierFlags
            guard flags.contains(.option) || flags.contains(.command) else { return event }
            let delta = event.scrollingDeltaY
            guard abs(delta) > 0.01 else { return event }
            MainActor.assumeIsolated {
                guard AppState.shared.viewerID != nil else { return }
                let factor: CGFloat = event.hasPreciseScrollingDeltas ? 0.012 : 0.07
                let zoom = AppState.shared.zoom + delta * factor
                AppState.shared.zoom = min(6, max(1, zoom))
            }
            return nil
        }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        keyMonitor = nil
        scrollMonitor = nil
    }

    private func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let found = item as? URL {
                url = found
            } else {
                url = nil
            }
            guard let url else { return }
            Task { @MainActor in
                AppState.shared.openExternal([url])
            }
        }
        return true
    }
}

struct Sidebar: View {
    @Bindable var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Mark(size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sable")
                        .font(.system(size: 22, weight: .medium, design: .serif))
                        .foregroundStyle(Palette.ink)
                    Text("只看这个文件夹")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.mute)
                }
            }
            .padding(.top, 4)

            BrassButton(title: "打开文件夹", systemImage: "folder") {
                app.chooseFolder()
            }

            if let folder = app.folder {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: "当前")
                    Text(folder.lastPathComponent)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                    Text(folder.path)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.mute)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Button("复制文件夹路径") {
                        app.copyFolderPath()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.brass)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.faint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 0) {
                countBlock("图片", app.counts.image)
                countBlock("视频", app.counts.video)
                countBlock("音乐", app.counts.audio)
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "排序")
                Picker("排序", selection: Binding(
                    get: { app.sort },
                    set: { app.setSort($0) }
                )) {
                    ForEach(GallerySort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Toggle(isOn: Binding(
                get: { app.recursive },
                set: { app.setRecursive($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("包含子文件夹")
                        .font(.system(size: 12, weight: .medium))
                    Text("默认只看打开的这一层")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.mute)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            recentList

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 4) {
                if app.scanning {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在读取")
                    }
                } else {
                    Text("\(app.items.count) 项 · \(Format.bytes(app.counts.bytes))")
                }
                Text(app.truncated ? "只列出前 20000 个" : "扫描 \(Format.milliseconds(app.lastScanMS))")
                Button("重新读取") {
                    Task { await app.scan() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.mute)
                .padding(.top, 4)
            }
            .font(.system(size: 11))
            .foregroundStyle(Palette.mute)
            .monospacedDigit()
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.sidebar)
    }

    private var recentList: some View {
        let paths = app.recentPaths.filter {
            $0 != app.folder?.path && FileManager.default.fileExists(atPath: $0)
        }
        return VStack(alignment: .leading, spacing: 6) {
            if !paths.isEmpty {
                SectionLabel(text: "最近")
                ForEach(paths.prefix(6), id: \.self) { path in
                    Button {
                        app.openFolder(URL(fileURLWithPath: path))
                    } label: {
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .help(path)
                }
            }
        }
    }

    private func countBlock(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 16, weight: .medium, design: .serif))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Palette.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TopBar: View {
    @Bindable var app: AppState
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                breadcrumb
                Spacer(minLength: 8)
                searchField
                copyMenu
            }
            HStack(spacing: 6) {
                ForEach(GalleryFilter.allCases) { filter in
                    Button {
                        app.setFilter(filter)
                    } label: {
                        Text("\(filter.title) \(count(filter))")
                    }
                    .buttonStyle(ChipButtonStyle(on: app.filter == filter))
                }
                Spacer()
                Text(app.scanning ? "读取中" : "\(app.visible.count) 个")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Palette.mute)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var breadcrumb: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                let crumbs = crumbs(of: app.folder)
                ForEach(Array(crumbs.enumerated()), id: \.element.path) { index, url in
                    Button(url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent) {
                        app.openFolder(url)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: url.path == app.folder?.path ? .semibold : .regular))
                    .foregroundStyle(url.path == app.folder?.path ? Palette.ink : Palette.mute)
                    .lineLimit(1)
                    if index < crumbs.count - 1 {
                        Text("/")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.mute.opacity(0.7))
                    }
                }
            }
        }
        .frame(maxWidth: 420)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.mute)
            TextField("搜索名称", text: $app.query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused(searchFocused)
                .onKeyPress(.escape) {
                    app.query = ""
                    app.recompute()
                    searchFocused.wrappedValue = false
                    return .handled
                }
            if !app.query.isEmpty {
                Button {
                    app.query = ""
                    app.recompute()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.mute)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 210, height: 30)
        .background(Palette.faint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var copyMenu: some View {
        Menu {
            Button("复制路径") { app.copyPaths() }
            Button("复制相对路径") { app.copyRelative() }
            Button("复制终端路径") { app.copyShell() }
            Button("复制文件名") { app.copyNames() }
            Divider()
            Button("复制文件") { app.copyFiles() }
            Button("复制图片") { app.copyImages() }
            Button("复制信息") { app.copyInfo() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.doc")
                Text("复制")
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.88))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Palette.brass, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("复制路径、文件或图片")
    }

    private func count(_ filter: GalleryFilter) -> Int {
        switch filter {
        case .all: app.items.count
        case .image: app.counts.image
        case .video: app.counts.video
        case .audio: app.counts.audio
        case .favorite: app.counts.favorite
        }
    }

    private func crumbs(of folder: URL?) -> [URL] {
        guard var current = folder?.standardizedFileURL else { return [] }
        var urls: [URL] = []
        while true {
            urls.append(current)
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path || urls.count >= 5 { break }
            current = parent
        }
        return Array(urls.reversed())
    }
}

struct SnapshotAnchor: NSViewRepresentable {
    var name: String?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let name, context.coordinator.fired != name else { return }
        context.coordinator.fired = name
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Self.waitAndRender(from: nsView, name: name, tries: 0)
        }
    }

    final class Coordinator {
        var fired: String?
    }

    static func waitAndRender(from view: NSView, name: String, tries: Int) {
        MainActor.assumeIsolated {
            let loaded = !AppState.shared.items.isEmpty && tries >= 12
            if !loaded && tries < 24 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    waitAndRender(from: view, name: name, tries: tries + 1)
                }
                return
            }
            guard let window = view.window, let content = window.contentView else {
                try? "no-window tries=\(tries)\n".write(toFile: "/tmp/sable-shot-log.txt", atomically: true, encoding: .utf8)
                try? "ready\n".write(toFile: "/tmp/sable-shot-ready", atomically: true, encoding: .utf8)
                return
            }
            content.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let data = render(content)
            if let data {
                try? data.write(to: URL(fileURLWithPath: "/tmp/sable-shot-\(name).png"))
            }
            let note = "tries=\(tries) bounds=\(content.bounds) bytes=\(data?.count ?? 0) items=\(AppState.shared.items.count) viewer=\(AppState.shared.viewerID != nil)"
            try? note.write(toFile: "/tmp/sable-shot-log.txt", atomically: true, encoding: .utf8)
            try? "ready\n".write(toFile: "/tmp/sable-shot-ready", atomically: true, encoding: .utf8)
        }
    }

    static func render(_ view: NSView) -> Data? {
        let bounds = view.bounds
        guard bounds.width > 50, bounds.height > 50 else { return nil }
        let scale = view.window?.backingScaleFactor ?? 2
        let width = Int((bounds.width * scale).rounded())
        let height = Int((bounds.height * scale).rounded())
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        if view.layer == nil { view.wantsLayer = true }
        view.layer?.render(in: context)
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

struct ToastView: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.88))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Palette.brass, in: Capsule())
            .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 24)
            .allowsHitTesting(false)
    }
}

struct DropOverlay: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Palette.brass, style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
            .background(Palette.brass.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(18)
            .overlay {
                VStack(spacing: 8) {
                    Mark(size: 42)
                    Text("松开，打开这个文件夹")
                        .font(.system(size: 18, weight: .medium, design: .serif))
                        .foregroundStyle(Palette.brass)
                }
            }
            .allowsHitTesting(false)
    }
}
