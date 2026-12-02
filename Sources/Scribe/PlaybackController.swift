import AVFoundation
import Combine
import ScribeCore

@MainActor
final class PlaybackController: ObservableObject {
    @Published var isPlaying = false
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published private(set) var previewSpeakerID: String?
    @Published var rate: Float = 1 {
        didSet { players.forEach { $0.rate = rate } }
    }
    private var players: [AVAudioPlayer] = []
    private var timer: Timer?
    private var recordingID: String?
    private var previewEnd: Double?

    deinit { timer?.invalidate() }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
    }

    func load(_ recording: Recording?, directory: URL?) throws {
        guard recording?.id != recordingID else { return }
        pause(); clearPreview(); players = []; position = 0; duration = recording?.duration ?? 0; recordingID = nil
        guard let recording, let directory else { return }
        var loaded: [AVAudioPlayer] = []
        for track in [AudioTrack.system, .microphone] {
            let url = RecordingStorage.audioURL(for: track, in: directory)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let player = try AVAudioPlayer(contentsOf: url)
            player.enableRate = true; player.rate = rate; player.prepareToPlay()
            loaded.append(player)
        }
        players = loaded
        duration = max(duration, players.map(\.duration).max() ?? 0)
        recordingID = recording.id
    }

    var hasAudio: Bool { !players.isEmpty }

    func toggle() { isPlaying ? pause() : play() }
    func play() {
        guard let first = players.first else { return }
        if position >= duration { seek(to: 0) }
        // All players use the same device clock so microphone and system tracks start together.
        let when = first.deviceCurrentTime + 0.08
        players.forEach { _ = $0.play(atTime: when) }
        isPlaying = true
        startTimer()
    }
    func pause() {
        timer?.invalidate(); timer = nil
        players.forEach { $0.pause() }
        isPlaying = false
    }
    func seek(to value: Double) {
        clearPreview()
        position = min(max(0, value), duration)
        let playing = isPlaying
        pause()
        players.forEach { $0.currentTime = min(position, $0.duration) }
        if playing { play() }
    }
    func playSegment(_ segment: TranscriptSegment) { seek(to: segment.start); if !isPlaying { play() } }

    func toggleSpeakerPreview(_ segment: TranscriptSegment) {
        guard hasAudio, segment.recordingID == recordingID, segment.start.isFinite, segment.end.isFinite else { return }
        if previewSpeakerID == segment.speakerID, let previewEnd, position < previewEnd {
            if isPlaying { pause() } else { play() }
            return
        }
        let start = max(0, segment.start), end = min(duration, segment.end)
        guard end > start else { return }
        pause()
        seek(to: start)
        previewSpeakerID = segment.speakerID
        previewEnd = end
        play()
    }

    func stopSpeakerPreview() {
        guard previewSpeakerID != nil else { return }
        pause()
        clearPreview()
    }

    private func clearPreview() {
        if previewSpeakerID != nil { previewSpeakerID = nil }
        previewEnd = nil
    }

    private func tick() {
        guard isPlaying else { return }
        position = players.map(\.currentTime).max() ?? 0
        if let end = previewEnd, position >= end {
            pause()
            seek(to: end)
        } else if !players.contains(where: \.isPlaying) {
            pause(); clearPreview(); position = duration
        }
    }
}
