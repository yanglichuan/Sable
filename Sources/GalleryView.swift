import AppKit
import SwiftUI

struct WidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct GalleryView: View {
    @Bindable var app: AppState
    private let columns = [GridItem(.adaptive(minimum: 176, maximum: 248), spacing: 16)]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if app.visible.isEmpty && !app.scanning {
                    empty
                } else {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(app.visible) { item in
                            GalleryCell(app: app, item: item)
                                .id(item.id)
                        }
                    }
                    .padding(20)
                }
            }
            .onChange(of: app.scrollTarget) { _, target in
                guard let target else { return }
                proxy.scrollTo(target, anchor: .center)
                DispatchQueue.main.async {
                    if app.scrollTarget == target { app.scrollTarget = nil }
                }
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: WidthKey.self, value: geo.size.width)
            }
        }
        .onPreferenceChange(WidthKey.self) { width in
            let estimate = max(1, Int((width + 16) / 192))
            if estimate != app.columnEstimate {
                app.columnEstimate = estimate
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text(app.query.isEmpty && app.filter == .all ? "这里没有图片、视频或音乐" : "没有符合的文件")
                .font(.system(size: 16, weight: .medium, design: .serif))
            if !app.query.isEmpty || app.filter != .all {
                Button("看全部") {
                    app.query = ""
                    app.setFilter(.all)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.brass)
            }
        }
        .foregroundStyle(Palette.mute)
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}

struct GalleryCell: View {
    @Bindable var app: AppState
    let item: MediaItem
    @State private var hovering = false

    private var selected: Bool { app.selection.contains(item.id) }
    private var favored: Bool { app.favorites.contains(item.id) }
    private var playing: Bool {
        app.playback.itemID == item.id && app.playback.mode == .audio && app.playback.isPlaying
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                MediaThumb(item: item, playing: playing)
                if item.kind == .video {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                if favored && !hovering {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.brass)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                if hovering {
                    HStack(spacing: 6) {
                        hoverButton("doc.on.doc", "复制路径") { app.copyPaths(of: item) }
                        hoverButton(favored ? "star.fill" : "star", favored ? "取消收藏" : "收藏") {
                            app.toggleFavorite(item)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Palette.brass : Color.white.opacity(0.08), lineWidth: selected ? 1.6 : 1)
            )

            Text(item.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            if app.recursive {
                Text(item.parentName)
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.mute)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { app.openViewer(item) }
        .onTapGesture { app.click(item) }
        .contextMenu { context }
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .help(item.url.path)
        .accessibilityLabel("\(item.name)，\(item.kind.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func hoverButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(.black.opacity(0.58), in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private var context: some View {
        Button("打开") { app.openViewer(item) }
        Button("用默认应用打开") { app.openDefault(item) }
        Divider()
        Button("复制路径") { app.copyPaths(of: item) }
        Button("复制相对路径") { app.copyRelative(of: item) }
        Button("复制终端路径") { app.copyShell(of: item) }
        Button("复制文件名") { app.copyNames(of: item) }
        Button("复制文件") { app.copyFiles(of: item) }
        if item.kind == .image {
            Button("复制图片") { app.copyImages(of: item) }
        }
        Button("复制信息") { app.copyInfo(of: item) }
        Divider()
        Button(favored ? "取消收藏" : "收藏") { app.toggleFavorite(item) }
        Button("在访达中显示") { app.reveal(item) }
    }
}

struct MediaThumb: View {
    let item: MediaItem
    var playing = false
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            placeholder
            if item.kind == .audio {
                AudioArt(name: item.name, playing: playing)
            } else if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFill()
            } else if failed {
                Image(systemName: "photo")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(Palette.mute)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .task(id: item.thumbKey) {
            guard item.kind != .audio else { return }
            let data = await Thumbnails.shared.data(for: item)
            if Task.isCancelled { return }
            if let data, let image = NSImage(data: data) {
                self.image = image
            } else {
                failed = true
            }
        }
    }

    private var placeholder: Color {
        let hue = Double(Hash64.fnv(item.id) % 28) / 360
        return Color(hue: 0.07 + hue, saturation: 0.22, brightness: 0.16)
    }
}

struct AudioArt: View {
    let name: String
    var playing: Bool

    var body: some View {
        let shift = Double(Hash64.fnv(name) % 24) / 240
        ZStack {
            LinearGradient(
                colors: [
                    Color(hue: 0.08 + shift, saturation: 0.42, brightness: 0.34),
                    Color(red: 0.08, green: 0.07, blue: 0.06),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .stroke(Palette.brass.opacity(0.8), lineWidth: 1.1)
                .padding(18)
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                .padding(30)
            Circle()
                .fill(Palette.brass)
                .frame(width: 7, height: 7)
            if playing {
                PulseBars()
                    .frame(width: 18, height: 12)
                    .offset(y: 26)
            }
        }
    }
}

struct PulseBars: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<3, id: \.self) { index in
                    let phase = time * 5 + Double(index) * 0.7
                    Capsule()
                        .fill(Palette.brass)
                        .frame(width: 3, height: 4 + abs(sin(phase)) * 8)
                }
            }
        }
    }
}
