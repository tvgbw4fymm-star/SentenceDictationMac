import Foundation
import AVFoundation
import DictationCore

@MainActor
final class AudioPlayerController: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var window: PlaybackWindow?
    @Published private(set) var errorMessage: String?
    @Published private(set) var sourceName: String = ""

    private var player: AVAudioPlayer?
    private var loadedURL: URL?
    private var timer: Timer?

    var elapsed: Double {
        guard let window else { return 0 }
        return window.elapsed(for: currentTime)
    }

    var duration: Double { window?.duration ?? 0 }
    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(elapsed / duration, 0), 1)
    }

    func configure(url: URL, preferredWindow: PlaybackWindow?) {
        errorMessage = nil
        sourceName = url.lastPathComponent
        let sameURL = loadedURL?.standardizedFileURL == url.standardizedFileURL
        if sameURL, let player {
            pause()
            applyWindow(preferredWindow, player: player, fallbackToFullFile: preferredWindow == nil)
            return
        }

        pause()
        player = nil
        loadedURL = nil
        window = nil
        currentTime = 0

        guard FileManager.default.fileExists(atPath: url.path) else {
            errorMessage = "No se encontró el audio local de esta frase."
            return
        }
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: url)
            newPlayer.prepareToPlay()
            player = newPlayer
            loadedURL = url
            applyWindow(preferredWindow, player: newPlayer, fallbackToFullFile: preferredWindow == nil)
        } catch {
            errorMessage = "No se pudo cargar el audio: \(error.localizedDescription)"
        }
    }

    func clear() {
        pause()
        player?.stop()
        player = nil
        loadedURL = nil
        window = nil
        currentTime = 0
        errorMessage = nil
        sourceName = ""
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func play() {
        guard let player, let window else { return }
        errorMessage = nil
        // `currentTime` is the displayed source of truth while paused. AVAudioPlayer
        // can reset its own currentTime after a clip reaches its end.
        let base = isPlaying ? player.currentTime : currentTime
        if window.isAtEnd(base) {
            player.currentTime = window.start
            currentTime = window.start
        } else {
            player.currentTime = window.clamped(base)
            currentTime = window.clamped(base)
        }
        if player.play() {
            isPlaying = true
            startTimer()
        } else {
            errorMessage = "El audio no se puede reproducir."
        }
    }

    func pause() {
        if let player {
            currentTime = player.currentTime
        }
        player?.pause()
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    /// Seeks by three seconds (or any delta) within the current sentence only.
    func seek(by delta: Double) {
        guard let player, let window else { return }
        // Use the published position when paused so seeks remain correct after
        // the underlying player has naturally reset its own time at the end.
        let origin = isPlaying ? player.currentTime : currentTime
        let target = window.seek(from: origin, by: delta)
        player.currentTime = target
        currentTime = target
        if isPlaying, window.isAtEnd(target) {
            pauseAtWindowEnd(window: window)
        }
    }

    func seekToStart() {
        guard let player, let window else { return }
        let wasPlaying = isPlaying
        player.currentTime = window.start
        currentTime = window.start
        if wasPlaying { startTimer() }
    }

    private func applyWindow(
        _ preferred: PlaybackWindow?,
        player: AVAudioPlayer,
        fallbackToFullFile: Bool
    ) {
        let full = PlaybackWindow(start: 0, end: player.duration)
        var chosen: PlaybackWindow?
        if let preferred {
            let start = preferred.start
            let end = min(preferred.end, player.duration)
            if start < end, start < player.duration {
                chosen = PlaybackWindow(start: start, end: end)
            }
        }
        if chosen == nil, fallbackToFullFile || preferred == nil {
            chosen = full
        }
        guard let chosen else {
            self.window = nil
            errorMessage = "El intervalo de esta frase supera la duración del audio."
            return
        }
        window = chosen
        player.currentTime = chosen.start
        currentTime = chosen.start
        isPlaying = false
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.035, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard let player, let window else { return }
        if player.isPlaying {
            currentTime = player.currentTime
        }
        if currentTime >= window.end - 0.006 || !player.isPlaying {
            pauseAtWindowEnd(window: window)
        }
    }

    private func pauseAtWindowEnd(window: PlaybackWindow) {
        pause()
        player?.currentTime = window.end
        currentTime = window.end
    }
}
