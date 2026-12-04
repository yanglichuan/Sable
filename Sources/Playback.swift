import AVFoundation
import Foundation
import Observation

@MainActor
enum PlaybackBridge {
    static weak var target: Playback?
    static func ended() { target?.handleEnded() }
}

@MainActor
@Observable
final class Playback {
    enum Mode: Equatable {
        case none, audio, video
    }

    var mode: Mode = .none
    var itemID: String?
    var title = ""
    var isPlaying = false
    var current: Double = 0
    var duration: Double = 0
    var peaks: [Float] = []
    var muted = false
    var loop = false
    var failed = false
    private(set) var player: AVPlayer?
    var onEnded: (() -> Void)?

    private var poll: Task<Void, Never>?
    private var endObserver: NSObjectProtocol?

    func playAudio(_ item: MediaItem) {
        if itemID == item.id, mode == .audio {
            toggle()
            return
        }
        start(item, mode: .audio)
        peaks = []
        let url = item.url
        Task {
            let made = await Task.detached(priority: .utility) {
                Peaks.compute(url: url)
            }.value
            if self.itemID == item.id {
                self.peaks = made
            }
        }
    }

    @discardableResult
    func videoPlayer(for item: MediaItem) -> AVPlayer {
        if itemID == item.id, mode == .video, let player {
            return player
        }
        start(item, mode: .video)
        return player!
    }

    func toggle() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
            failed = false
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func stop() {
        tearDown()
        player?.pause()
        player = nil
        mode = .none
        itemID = nil
        title = ""
        isPlaying = false
        current = 0
        duration = 0
        peaks = []
        failed = false
        if PlaybackBridge.target === self {
            PlaybackBridge.target = nil
        }
    }

    func seek(to seconds: Double) {
        guard let player else { return }
        let clamped = max(0, seconds)
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        current = clamped
    }

    func toggleMute() {
        muted.toggle()
        player?.volume = muted ? 0 : 1
    }

    func handleEnded() {
        if loop {
            seek(to: 0)
            player?.play()
            isPlaying = true
            return
        }
        isPlaying = false
        if duration > 0 { current = duration }
        onEnded?()
    }

    private func start(_ item: MediaItem, mode: Mode) {
        tearDown()
        failed = false
        let player = AVPlayer(url: item.url)
        player.volume = muted ? 0 : 1
        player.actionAtItemEnd = .pause
        self.player = player
        self.mode = mode
        self.itemID = item.id
        self.title = item.name
        self.current = 0
        self.duration = 0
        self.isPlaying = true
        PlaybackBridge.target = self
        observeEnd(of: player)
        startPolling()
        player.play()
    }

    private func startPolling() {
        poll?.cancel()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 80_000_000)
                if Task.isCancelled { return }
                self?.pullTime()
            }
        }
    }

    private func pullTime() {
        guard let player, let item = player.currentItem else { return }
        let seconds = item.currentTime().seconds
        if seconds.isFinite, abs(seconds - current) > 0.04 {
            current = seconds
        }
        let length = item.duration.seconds
        if length.isFinite, length > 0, abs(length - duration) > 0.05 {
            duration = length
        }
        let status = player.timeControlStatus
        let playingNow = status == .playing || status == .waitingToPlayAtSpecifiedRate
        if playingNow != isPlaying { isPlaying = playingNow }
        if item.status == .failed, !failed {
            failed = true
            isPlaying = false
        }
    }

    private func observeEnd(of player: AVPlayer) {
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { _ in
            Task { @MainActor in
                PlaybackBridge.ended()
            }
        }
    }

    private func tearDown() {
        poll?.cancel()
        poll = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }
}

enum Peaks {
    nonisolated static func compute(url: URL, buckets: Int = 64) -> [Float] {
        guard let file = try? AVAudioFile(forReading: url) else { return [] }
        let total = file.length
        guard total > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else {
            return []
        }
        var result = [Float](repeating: 0, count: buckets)
        let step = max(AVAudioFramePosition(1), total / AVAudioFramePosition(buckets))
        for index in 0..<buckets {
            let position = min(total - 1, AVAudioFramePosition(index) * step)
            file.framePosition = position
            buffer.frameLength = 0
            try? file.read(into: buffer, frameCount: 4096)
            let frames = Int(buffer.frameLength)
            guard frames > 0, let channels = buffer.floatChannelData else { continue }
            let samples = channels[0]
            var peak: Float = 0
            var cursor = 0
            while cursor < frames {
                peak = max(peak, abs(samples[cursor]))
                cursor += 8
            }
            result[index] = peak
        }
        let maxPeak = result.max() ?? 0
        guard maxPeak > 0.000_1 else { return result }
        for index in result.indices {
            result[index] /= maxPeak
        }
        return result
    }
}
