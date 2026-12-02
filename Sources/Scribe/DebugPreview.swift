#if DEBUG
import AppKit
import SwiftUI

private struct DebugPreviewModifier: ViewModifier {
    @ObservedObject var model: AppModel

    func body(content: Content) -> some View {
        content.onAppear {
            preparePlayback()
            if ProcessInfo.processInfo.environment["SCRIBE_PREVIEW_SCREEN"] == "settings" {
                model.showSettings = true
            }
            captureSnapshotIfRequested()
        }
    }

    private func preparePlayback() {
        guard model.isDemo,
              let value = ProcessInfo.processInfo.environment["SCRIBE_PREVIEW_PLAYBACK_POSITION"],
              let position = Double(value), let recording = model.selectedRecording else { return }
        do {
            let directory = model.directory(for: recording)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var writer: AudioTrackWriter? = try AudioTrackWriter(
                url: directory.appendingPathComponent("system.caf"), startHostTime: 1, meter: { _ in }
            )
            try writer?.finish(duration: 180)
            writer = nil
            try model.playback.load(nil, directory: nil)
            try model.playback.load(recording, directory: directory)
            model.playback.seek(to: position)
            model.playback.play()
        } catch {
            NSLog("Could not prepare playback preview: %@", error.localizedDescription)
        }
    }

    private func captureSnapshotIfRequested() {
        guard let destination = ProcessInfo.processInfo.environment["SCRIBE_SNAPSHOT_PATH"] else { return }
        Task { @MainActor in
            let window = NSApplication.shared.windows.first(where: { $0.canBecomeMain })
            window?.makeFirstResponder(nil)
            window?.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            try? await Task.sleep(for: .seconds(3))
            window?.contentView?.layoutSubtreeIfNeeded()
            window?.displayIfNeeded()
            if ProcessInfo.processInfo.environment["SCRIBE_SNAPSHOT_METHOD"] == "screen", let rootWindow = window {
                captureWindow(rootWindow, destination: destination)
            } else {
                captureView(destination: destination)
            }
            NSApplication.shared.terminate(nil)
        }
    }

    private func captureWindow(_ rootWindow: NSWindow, destination: String) {
        let window = rootWindow.attachedSheet ?? rootWindow
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l", String(window.windowNumber), destination]
        if ProcessInfo.processInfo.environment["SCRIBE_SNAPSHOT_SIDEBAR"] == "1",
           let content = window.contentView,
           let scroll = RecordingListSelectionAppearance.table(in: content)?.enclosingScrollView,
           let screen = NSScreen.screens.first {
            let listFrame = window.convertToScreen(scroll.convert(scroll.bounds, to: nil))
            let frame = window.frame
            let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber)) as? [[String: Any]]
            let bounds = info?.first?[kCGWindowBounds as String] as? [String: Any]
            let windowBounds = bounds.flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
            let x = windowBounds?.minX ?? frame.minX
            let y = windowBounds?.minY ?? screen.frame.maxY - frame.maxY
            let height = windowBounds?.height ?? frame.height
            capture.arguments = ["-x", "-R", "\(Int(x)),\(Int(y)),\(Int(listFrame.maxX - frame.minX)),\(Int(height))", destination]
        }
        do {
            try capture.run()
            capture.waitUntilExit()
        } catch {
            NSLog("Could not capture the preview: %@", error.localizedDescription)
        }
    }

    private func captureView(destination: String) {
        guard let contentView = NSApplication.shared.windows.first(where: { $0.canBecomeMain })?.contentView else { return }
        let view = contentView.superview ?? contentView
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let data = bitmap.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: destination))
        }
    }
}

extension View {
    func debugPreview(model: AppModel) -> some View {
        modifier(DebugPreviewModifier(model: model))
    }
}
#else
import SwiftUI

extension View {
    func debugPreview(model: AppModel) -> some View { self }
}
#endif
