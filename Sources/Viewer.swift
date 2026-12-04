import AppKit
import AVKit
import SwiftUI

struct Viewer: View {
    @Bindable var app: AppState
    let item: MediaItem
    @State private var bitmap: NSImage?
    @State private var animated = false

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            stage
            LinearGradient(colors: [Color.black.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 140)
                .frame(maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
            LinearGradient(colors: [.clear, Color.black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
                .frame(height: 180)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                if app.playback.mode == .audio {
                    nowPlaying
                }
                filmstrip
            }
            HStack {
                stepButton("chevron.left", enabled: neighbor(-1) != nil) { app.stepViewer(-1) }
                Spacer()
                stepButton("chevron.right", enabled: neighbor(1) != nil) { app.stepViewer(1) }
            }
            .padding(.horizontal, 18)
            if item.kind == .video, app.playback.failed, app.playback.itemID == item.id {
                VStack(spacing: 12) {
                    Text("这个格式，内置播放器放不了")
                        .font(.system(size: 15, weight: .medium, design: .serif))
                    BrassButton(title: "用默认应用打开") { app.openDefault(item) }
                }
                .padding(22)
                .background(Palette.bg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .task(id: item.id) { await load() }
        .onAppear {
            if item.kind == .video { app.playback.videoPlayer(for: item) }
        }
        .onChange(of: item.id) { _, _ in
            animated = false
            if item.kind == .video { app.playback.videoPlayer(for: item) }
        }
    }

    @ViewBuilder
    private var stage: some View {
        if item.kind == .video {
            ZStack {
                if bitmap == nil { MediaThumb(item: item) }
                if let player = app.playback.player, app.playback.itemID == item.id, app.playback.mode == .video {
                    PlayerSurface(player: player)
                }
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 72)
        } else if animated {
            GIFView(url: item.url)
                .padding(48)
        } else if let bitmap {
            ZoomImage(image: bitmap, itemID: item.id, app: app)
                .padding(.horizontal, 36)
                .padding(.vertical, 64)
        } else {
            ProgressView()
                .controlSize(.small)
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(position)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.62))
            }
            .padding(.leading, 12)
            Spacer()
            circleButton("doc.on.doc", "复制路径") { app.copyPaths(of: item) }
            if item.kind == .image {
                circleButton("photo", "复制图片") { app.copyImages(of: item) }
            }
            circleButton(app.slideshow ? "pause.fill" : "play.fill", "幻灯片") {
                guard item.kind == .image else { return }
                app.setSlideshow(!app.slideshow)
            }
            .opacity(item.kind == .image ? 1 : 0.35)
            circleButton("arrow.up.left.and.arrow.down.right", "适应窗口") { app.zoom = 1 }
            circleButton("xmark", "关闭") { app.closeViewer() }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var filmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(app.visible) { media in
                        MediaThumb(item: media, playing: false)
                            .frame(width: 58, height: 58)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(media.id == item.id ? Palette.brass : Color.white.opacity(0.12), lineWidth: media.id == item.id ? 1.6 : 1)
                            )
                            .id(media.id)
                            .onTapGesture { app.show(media) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .onAppear { proxy.scrollTo(item.id, anchor: .center) }
            .onChange(of: item.id) { _, id in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
        .frame(height: 82)
    }

    private var nowPlaying: some View {
        HStack(spacing: 8) {
            Image(systemName: "music.note")
            Text(app.playback.title)
                .lineLimit(1)
            Spacer()
            Button(app.playback.isPlaying ? "暂停" : "继续") {
                app.playback.toggle()
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.brass)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.86))
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
    }

    private var position: String {
        guard let index = app.visible.firstIndex(where: { $0.id == item.id }) else { return item.kind.label }
        return "\(index + 1) / \(app.visible.count) · \(item.kind.label)"
    }

    private func neighbor(_ delta: Int) -> MediaItem? {
        guard let index = app.visible.firstIndex(where: { $0.id == item.id }) else { return nil }
        let next = index + delta
        guard app.visible.indices.contains(next) else { return nil }
        return app.visible[next]
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(.black.opacity(0.38), in: Circle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.28)
        .disabled(!enabled)
    }

    private func circleButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(.black.opacity(0.45), in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func load() async {
        let token = item.id
        animated = false
        if item.kind == .image || item.kind == .video {
            let thumb = await Thumbnails.shared.data(for: item)
            guard app.viewerID == token else { return }
            if let thumb, let image = NSImage(data: thumb) {
                bitmap = image
            }
        }
        guard item.kind == .image else { return }
        let url = item.url
        let moving = await Task.detached(priority: .userInitiated) {
            StillImage.isAnimated(url)
        }.value
        guard app.viewerID == token else { return }
        if moving {
            animated = true
            return
        }
        let data = await Thumbnails.shared.display(url: url, maxPixel: 2400)
        guard app.viewerID == token, let data, let image = NSImage(data: data) else { return }
        bitmap = image
        await preloadNeighbors(around: token)
    }

    private func preloadNeighbors(around token: String) async {
        let list = app.visible
        guard let index = list.firstIndex(where: { $0.id == token }) else { return }
        for offset in [-1, 1] {
            let next = index + offset
            guard list.indices.contains(next) else { continue }
            let media = list[next]
            guard media.kind == .image else { continue }
            _ = await Thumbnails.shared.display(url: media.url, maxPixel: 1800)
        }
    }
}

struct ZoomImage: View {
    let image: NSImage
    let itemID: String
    @Bindable var app: AppState
    @State private var pan: CGSize = .zero
    @State private var drag: CGSize = .zero
    @State private var pinchBase: CGFloat?

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .scaleEffect(app.zoom)
            .offset(x: pan.width + drag.width, y: pan.height + drag.height)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        guard app.zoom > 1.01 else { return }
                        drag = value.translation
                    }
                    .onEnded { value in
                        guard app.zoom > 1.01 else { return }
                        pan.width += value.translation.width
                        pan.height += value.translation.height
                        drag = .zero
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { value in
                        let base = pinchBase ?? app.zoom
                        pinchBase = base
                        app.zoom = min(6, max(1, base * value))
                    }
                    .onEnded { _ in
                        pinchBase = nil
                    }
            )
            .onTapGesture(count: 2) {
                if app.zoom > 1.05 {
                    app.zoom = 1
                    pan = .zero
                    drag = .zero
                } else {
                    app.zoom = 2
                }
            }
            .onChange(of: itemID) { _, _ in
                pan = .zero
                drag = .zero
            }
            .onChange(of: app.zoom) { _, newValue in
                if newValue <= 1.01 {
                    pan = .zero
                    drag = .zero
                }
            }
    }
}

struct GIFView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.imageAlignment = .alignCenter
        view.animates = true
        view.image = NSImage(contentsOf: url)
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url
        view.image = NSImage(contentsOf: url)
        view.animates = true
    }

    final class Coordinator {
        var url: URL
        init(url: URL) { self.url = url }
    }
}

struct PlayerSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.videoGravity = .resizeAspect
        view.player = player
        view.showsFullScreenToggleButton = false
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player {
            view.player = player
        }
    }
}
