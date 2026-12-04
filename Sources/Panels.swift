import AppKit
import SwiftUI

struct Inspector: View {
    @Bindable var app: AppState
    @State private var details = Details.empty

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionLabel(text: "简介")
                if app.selection.count > 1 {
                    multi
                } else if let item = app.activeItem {
                    single(item)
                } else {
                    Text("选中一个文件，路径和尺寸会放在这里。")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.sidebar)
        .task(id: app.activeID) {
            guard let item = app.activeItem, app.selection.count <= 1 else {
                details = .empty
                return
            }
            details = await MetaLoader.load(item)
        }
    }

    private var multi: some View {
        let items = app.selectedItems
        let bytes = items.reduce(Int64(0)) { $0 + $1.byteSize }
        return VStack(alignment: .leading, spacing: 12) {
            Text("已选 \(items.count) 个")
                .font(.system(size: 18, weight: .medium, design: .serif))
                .foregroundStyle(Palette.ink)
            Text(Format.bytes(bytes))
                .font(.system(size: 12))
                .foregroundStyle(Palette.mute)
            actions
        }
    }

    private func single(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MediaThumb(item: item, playing: app.playback.itemID == item.id && app.playback.isPlaying)
                .frame(height: 168)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(item.name)
                .font(.system(size: 16, weight: .medium, design: .serif))
                .foregroundStyle(Palette.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 7) {
                row("种类", item.kind.label)
                row("大小", Format.bytes(item.byteSize))
                if let pixels = details.pixelLabel { row("尺寸", pixels) }
                if let duration = details.duration { row("时长", Format.clock(duration)) }
                if let captured = details.captured { row("拍摄", captured) }
                row("修改", Format.when(item.modified))
                if let codec = details.codec { row("编码", codec) }
                if let rate = details.sampleRate, let channels = details.channels {
                    row("音频", "\(rate) Hz · \(channels) 声道")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "路径")
                Text(item.url.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.ink.opacity(0.9))
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(Format.relative(url: item.url, root: app.folder))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.mute)
                    .textSelection(.enabled)
                    .lineLimit(2)
            }

            actions
            HStack(spacing: 12) {
                Button("访达") { app.reveal(item) }
                Button("默认应用") { app.openDefault(item) }
                Button(app.favorites.contains(item.id) ? "取消收藏" : "收藏") { app.toggleFavorite(item) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.brass)
        }
    }

    private var actions: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            Button("复制路径") { app.copyPaths() }
            Button("复制文件") { app.copyFiles() }
            Button("相对路径") { app.copyRelative() }
            Button("终端路径") { app.copyShell() }
            Button("文件名") { app.copyNames() }
            Button("信息") { app.copyInfo() }
            if app.activeItem?.kind == .image || app.selectedItems.contains(where: { $0.kind == .image }) {
                Button("复制图片") { app.copyImages() }
            }
        }
        .buttonStyle(QuietButtonStyle())
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(Palette.mute)
                .frame(width: 40, alignment: .leading)
            Text(value)
                .foregroundStyle(Palette.ink)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
    }
}

struct PlayerDock: View {
    @Bindable var app: AppState

    var body: some View {
        HStack(spacing: 14) {
            if let id = app.playback.itemID, let item = app.byID[id] {
                MediaThumb(item: item, playing: false)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(app.playback.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(app.playback.loop ? "单曲循环" : "播完继续下一首")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.mute)
            }
            .frame(width: 150, alignment: .leading)

            Waveform(
                peaks: app.playback.peaks,
                progress: progress
            ) { ratio in
                guard app.playback.duration > 0 else { return }
                app.playback.seek(to: ratio * app.playback.duration)
            }
            .frame(height: 36)

            Text("\(Format.clock(app.playback.current)) / \(Format.clock(app.playback.duration))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Palette.mute)
                .monospacedDigit()
                .frame(width: 92, alignment: .trailing)

            HStack(spacing: 8) {
                iconButton("backward.fill") { app.stepAudio(-1) }
                Button {
                    app.playback.toggle()
                } label: {
                    Image(systemName: app.playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.86))
                        .frame(width: 32, height: 32)
                        .background(Palette.brass, in: Circle())
                }
                .buttonStyle(.plain)
                iconButton("forward.fill") { app.stepAudio(1) }
                iconButton(app.playback.loop ? "repeat.1" : "repeat") { app.playback.loop.toggle() }
                iconButton(app.playback.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                    app.playback.toggleMute()
                }
                iconButton("xmark") { app.playback.stop() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Palette.sidebar)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private var progress: Double {
        guard app.playback.duration > 0 else { return 0 }
        return min(1, max(0, app.playback.current / app.playback.duration))
    }

    private func iconButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
    }
}

struct Waveform: View {
    var peaks: [Float]
    var progress: Double
    var onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                if peaks.isEmpty {
                    let bar = CGRect(x: 0, y: size.height / 2 - 1.5, width: size.width, height: 3)
                    context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(.white.opacity(0.16)))
                    let played = CGRect(x: 0, y: size.height / 2 - 1.5, width: size.width * progress, height: 3)
                    context.fill(Path(roundedRect: played, cornerRadius: 1.5), with: .color(Palette.brass))
                    return
                }
                let count = peaks.count
                let gap: CGFloat = 2
                let width = max(2, (size.width - gap * CGFloat(count - 1)) / CGFloat(count))
                let played = Int(progress * Double(count))
                for index in 0..<count {
                    let height = max(3, CGFloat(peaks[index]) * (size.height - 2))
                    let rect = CGRect(
                        x: CGFloat(index) * (width + gap),
                        y: (size.height - height) / 2,
                        width: width,
                        height: height
                    )
                    let color = index <= played ? Palette.brass : Color.white.opacity(0.22)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.4), with: .color(color))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let ratio = min(1, max(0, value.location.x / max(geo.size.width, 1)))
                        onSeek(ratio)
                    }
            )
        }
    }
}

struct WelcomeView: View {
    @Bindable var app: AppState

    var body: some View {
        VStack(spacing: 22) {
            Mark(size: 96)
            VStack(spacing: 8) {
                Text("Sable")
                    .font(.system(size: 52, weight: .medium, design: .serif))
                    .foregroundStyle(Palette.ink)
                Text("打开一个文件夹。\n只看里面的图片、视频和音乐。")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.mute)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }
            BrassButton(title: "打开文件夹", systemImage: "folder") {
                app.chooseFolder()
            }
            let paths = app.recentPaths.filter { FileManager.default.fileExists(atPath: $0) }
            if !paths.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "最近")
                    ForEach(paths.prefix(6), id: \.self) { path in
                        Button(URL(fileURLWithPath: path).lastPathComponent) {
                            app.openFolder(URL(fileURLWithPath: path))
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .help(path)
                    }
                }
                .frame(width: 220, alignment: .leading)
                .padding(.top, 8)
            }
            Text("也可以把文件夹拖到窗口上")
                .font(.system(size: 12))
                .foregroundStyle(Palette.mute)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct HelpOverlay: View {
    @Bindable var app: AppState

    private let rows: [(String, String)] = [
        ("← → ↑ ↓", "选择，查看时换一张"),
        ("↩", "打开"),
        ("空格", "快速查看，或播放音乐"),
        ("⌘ C", "把文件复制到剪贴板"),
        ("⌘ ⇧ C", "复制路径"),
        ("⌘ ⌥ C", "复制图片"),
        ("⌘ ⌥ ⇧ C", "复制相对路径"),
        ("⌘ ⌃ C", "复制信息"),
        ("⌘ R", "在访达中显示"),
        ("⌘ O", "打开文件夹"),
        ("⌘ ⇧ R", "重新读取"),
        ("⌘ F  /", "搜索"),
        ("⌘ A", "全选"),
        ("S", "收藏"),
        ("I", "简介"),
        ("F", "幻灯片"),
        ("M", "静音"),
        ("+  −  0", "缩放，0 为适应"),
        ("⌥ 滚动", "缩放"),
        ("双击", "放大或还原"),
        ("[  ]", "最近打开的文件夹"),
        ("?", "快捷键"),
        ("⎋", "关闭"),
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.46).ignoresSafeArea()
                .onTapGesture { app.showHelp = false }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("快捷键")
                        .font(.system(size: 22, weight: .medium, design: .serif))
                    Spacer()
                    Button {
                        app.showHelp = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.mute)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                    ForEach(rows, id: \.0) { row in
                        HStack(spacing: 8) {
                            KeyCap(text: row.0)
                            Text(row.1)
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.mute)
                                .lineLimit(2)
                        }
                    }
                }
            }
            .padding(22)
            .frame(width: 640)
            .background(Palette.sidebar, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Palette.line, lineWidth: 1)
            )
        }
    }
}

struct AboutOverlay: View {
    @Bindable var app: AppState
    @State private var sizeText = ""

    var body: some View {
        ZStack {
            Color.black.opacity(0.46).ignoresSafeArea()
                .onTapGesture { app.showAbout = false }
            VStack(spacing: 14) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 84, height: 84)
                } else {
                    Mark(size: 72)
                }
                Text("Sable")
                    .font(.system(size: 28, weight: .medium, design: .serif))
                Text("版本 \(BundleInfo.version) · 约 \(sizeText)")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.mute)
                Text("一个只看当前文件夹的本地媒体匣。\n图片、视频、音乐。不上传，不登录。")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink.opacity(0.86))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                BrassButton(title: "好") { app.showAbout = false }
                    .padding(.top, 6)
            }
            .padding(28)
            .frame(width: 380)
            .background(Palette.sidebar, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Palette.line, lineWidth: 1)
            )
        }
        .onAppear { sizeText = BundleInfo.sizeLabel }
    }
}
