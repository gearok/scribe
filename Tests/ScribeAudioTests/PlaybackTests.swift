import XCTest
import AVFoundation
import ScribeCore
@testable import Scribe

@MainActor
final class PlaybackTests: XCTestCase {
    func testSpeakerPreviewTogglesPausesSwitchesSpeakersAndFinishes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("scribe-speaker-preview-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_000)!
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData![0].initialize(repeating: 0, count: Int(buffer.frameLength))
        let file = try AVAudioFile(forWriting: directory.appendingPathComponent("system.caf"), settings: format.settings)
        try file.write(from: buffer)
        file.close()
        let recording = Recording(title: "Preview fixture", duration: 2, hasMicrophone: false)
        let first = TranscriptSegment(recordingID: recording.id, speakerID: "first", start: 0.1, end: 0.8, text: "First", track: .system)
        let second = TranscriptSegment(recordingID: recording.id, speakerID: "second", start: 1, end: 1.25, text: "Second", track: .system)
        let player = PlaybackController()
        defer { player.pause() }
        try player.load(recording, directory: directory)
        player.toggleSpeakerPreview(first)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.previewSpeakerID, "first")
        player.toggleSpeakerPreview(first)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.previewSpeakerID, "first")
        player.toggleSpeakerPreview(first)
        XCTAssertTrue(player.isPlaying)
        player.toggleSpeakerPreview(second)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.previewSpeakerID, "second")
        XCTAssertEqual(player.position, 1, accuracy: 0.01)
        for _ in 0..<150 where player.previewSpeakerID != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.previewSpeakerID)
        XCTAssertEqual(player.position, second.end, accuracy: 0.01)
        player.toggleSpeakerPreview(first)
        player.stopSpeakerPreview()
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.previewSpeakerID)
        player.playSegment(first)
        player.stopSpeakerPreview() // Closing the sheet must not stop unrelated playback.
        XCTAssertTrue(player.isPlaying)
        XCTAssertNil(player.previewSpeakerID)
    }

    func testFailedSecondTrackDoesNotLeavePartialPlaybackLoaded() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("scribe-playback-failure-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000)!
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData![0].initialize(repeating: 0, count: Int(buffer.frameLength))
        do {
            let file = try AVAudioFile(forWriting: directory.appendingPathComponent("system.caf"), settings: format.settings)
            try file.write(from: buffer)
        }
        try Data("invalid audio".utf8).write(to: directory.appendingPathComponent("microphone.caf"))
        let player = PlaybackController()
        let recording = Recording(title: "Broken microphone", duration: 1)
        XCTAssertThrowsError(try player.load(recording, directory: directory))
        XCTAssertFalse(player.hasAudio)
        player.play()
        XCTAssertFalse(player.isPlaying)
        try FileManager.default.removeItem(at: directory.appendingPathComponent("microphone.caf"))
        try player.load(recording, directory: directory)
        XCTAssertTrue(player.hasAudio)
    }

    func testParagraphPlaybackSeekingAndPausingDriveTheHighlight() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("scribe-playback-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 192_000)!
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData![0].initialize(repeating: 0, count: Int(buffer.frameLength))
        do {
            let file = try AVAudioFile(forWriting: directory.appendingPathComponent("system.caf"), settings: format.settings)
            try file.write(from: buffer)
        }
        let recording = Recording(title: "Silent playback fixture", duration: 12, hasMicrophone: false)
        let segments = [
            TranscriptSegment(id: "first", recordingID: recording.id, speakerID: "speaker", start: 1, end: 3, text: "First", track: .system),
            TranscriptSegment(id: "second", recordingID: recording.id, speakerID: "speaker", start: 5, end: 7, text: "Second", track: .system),
        ]
        let player = PlaybackController()
        defer { player.pause() }
        try player.load(recording, directory: directory)
        XCTAssertTrue(player.hasAudio)
        func state() -> TranscriptPlaybackState {
            TranscriptPlaybackState(segments: segments, position: player.position, isPlaying: player.isPlaying)
        }
        player.playSegment(segments[0])
        XCTAssertEqual(state().activeSegmentIDs, ["first"])
        player.seek(to: 5.5)
        XCTAssertEqual(state().activeSegmentIDs, ["second"])
        player.pause()
        XCTAssertTrue(state().activeSegmentIDs.isEmpty)
        XCTAssertNil(state().followingSegmentID)
        player.seek(to: 2)
        XCTAssertTrue(state().activeSegmentIDs.isEmpty)
        player.play()
        XCTAssertEqual(state().activeSegmentIDs, ["first"])
        try player.load(nil, directory: nil)
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(state().activeSegmentIDs.isEmpty)
    }
}
