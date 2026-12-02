import Foundation
import ScribeCore

enum RecordingStorage {
    static func compressedURL(for track: AudioTrack, in directory: URL) -> URL {
        directory.appendingPathComponent(track.rawValue + ".m4a")
    }

    /// Prefer the original while a replacement is being encoded or verified.
    static func audioURL(for track: AudioTrack, in directory: URL) -> URL {
        let original = directory.appendingPathComponent(track.filename)
        return FileManager.default.fileExists(atPath: original.path) ? original : compressedURL(for: track, in: directory)
    }

    static func hasUncompressedAudio(in directory: URL) -> Bool {
        [AudioTrack.microphone, .system].contains {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0.filename).path)
        }
    }

    /// Both saved tracks belong to the recording, including imported media's extracted audio.
    static func audioByteCount(in directory: URL) -> Int64 {
        [AudioTrack.microphone, .system].reduce(0) { total, track in
            // Count both if an interrupted replacement left the verified archive and original.
            [directory.appendingPathComponent(track.filename), compressedURL(for: track, in: directory)].reduce(total) { count, url in
                let values = try? url.resourceValues(forKeys: [.fileSizeKey])
                return count + Int64(values?.fileSize ?? 0)
            }
        }
    }

    /// Moves audio out of the live library before its database row is deleted.
    /// If the database transaction fails, the move can be rolled back without data loss.
    static func stageForDeletion(_ directory: URL, in rootDirectory: URL) throws -> URL? {
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
        let stagingRoot = rootDirectory.appendingPathComponent("Pending Deletions", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        // The directory name is the recording ID so launch-time recovery can
        // decide whether to restore or discard it after an interrupted delete.
        let staged = stagingRoot.appendingPathComponent(directory.lastPathComponent, isDirectory: true)
        try FileManager.default.moveItem(at: directory, to: staged)
        return staged
    }

    static func restoreAfterFailedDeletion(_ staged: URL?, to directory: URL) throws {
        guard let staged else { return }
        try FileManager.default.moveItem(at: staged, to: directory)
    }

    static func discardStagedDeletion(_ staged: URL?) {
        guard let staged else { return }
        try? FileManager.default.removeItem(at: staged)
    }

    static func reconcilePendingDeletions(liveRecordingIDs: Set<String>, in rootDirectory: URL) throws {
        let stagingRoot = rootDirectory.appendingPathComponent("Pending Deletions", isDirectory: true)
        guard FileManager.default.fileExists(atPath: stagingRoot.path) else { return }
        for staged in try FileManager.default.contentsOfDirectory(at: stagingRoot, includingPropertiesForKeys: nil) {
            let recordingID = staged.lastPathComponent
            guard liveRecordingIDs.contains(recordingID) else {
                try FileManager.default.removeItem(at: staged)
                continue
            }
            let destination = rootDirectory.appendingPathComponent("Recordings/\(recordingID)", isDirectory: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: staged)
            } else {
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: staged, to: destination)
            }
        }
        if (try FileManager.default.contentsOfDirectory(atPath: stagingRoot.path)).isEmpty {
            try FileManager.default.removeItem(at: stagingRoot)
        }
    }
}
