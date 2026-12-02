import SwiftUI
import AppKit

struct ScribeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    @StateObject private var updates = AppUpdater()
    @Environment(\.openWindow) private var openWindow

    init() {
        if ProcessInfo.processInfo.environment["SCRIBE_UI_LANGUAGE"] == nil { L10n.language.save() }
    }

    var body: some Scene {
        Window("Scribe", id: "main") {
            ContentView().environmentObject(model).environmentObject(updates)
                .environment(\.locale, model.interfaceLanguage.locale)
                .onAppear {
                    delegate.model = model
                    updates.start(model: model)
                }
                .debugPreview(model: model)
                .preferredColorScheme(effectiveAppearance.colorScheme)
                .onChange(of: effectiveAppearance, initial: true) { _, appearance in
                    // Apply to AppKit panels, menus, and updater windows as well as SwiftUI.
                    NSApplication.shared.appearance = appearance.nativeAppearance
                }
        }
        .defaultSize(width: 1280, height: 790)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(L10n.text("Check for Updates")) { updates.checkForUpdates() }
                    .disabled(!updates.isEnabled || !updates.canCheckForUpdates || updates.isBusy)
            }
            CommandGroup(replacing: .newItem) {
                Button(L10n.text("Start Recording")) { model.showNewRecording = true }.keyboardShortcut("n").disabled(model.isBusy || model.isDemo)
                Button(L10n.text("Import Audio or Video")) { model.importMedia() }.keyboardShortcut("o").disabled(model.isBusy || model.isDemo)
                Button(L10n.text("New Folder")) { model.showNewFolder = true }.keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button(L10n.text("Export Transcript")) { model.exportTranscript() }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(model.segments.isEmpty)
            }
            CommandGroup(replacing: .appSettings) {
                Button(L10n.text("Settings")) { model.showSettings = true }.keyboardShortcut(",")
            }
            CommandGroup(after: .textEditing) {
                Button(L10n.text("Search")) { model.searchFocusRequest += 1 }.keyboardShortcut("k")
                Button(L10n.text("Search Transcript")) { model.transcriptSearchFocusRequest += 1 }
                    .keyboardShortcut("f").disabled(model.segments.isEmpty)
            }
        }
        MenuBarExtra {
            if model.recordingID != nil {
                MenuBarRecordingClock(activity: model.recordingActivity)
                Button(L10n.text("Stop Recording")) { model.stopRecording() }
            } else {
                Button(L10n.text("Start Recording")) { activate(); model.showNewRecording = true }.disabled(model.isBusy || model.isDemo)
            }
            Button(L10n.text("Show Scribe")) { activate() }
            Divider()
            Button(L10n.text("Settings")) { activate(); model.showSettings = true }
            Button(L10n.text("Quit Scribe")) { NSApplication.shared.terminate(nil) }
        } label: {
            Image(nsImage: model.recordingID != nil ? ScribeAssets.recordingFeather : ScribeAssets.feather)
                .accessibilityLabel(model.recordingID != nil ? "Scribe · " + L10n.text("Recording") : "Scribe")
        }
    }

    private func activate() {
        openWindow(id: "main")
        NSApplication.shared.activate(ignoringOtherApps: true)
        NSApplication.shared.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }

    private var effectiveAppearance: AppAppearance {
        #if DEBUG
        if let value = ProcessInfo.processInfo.environment["SCRIBE_APPEARANCE"],
           let appearance = AppAppearance(rawValue: value) {
            return appearance
        }
        #endif
        return model.appearance
    }
}

private struct MenuBarRecordingClock: View {
    @ObservedObject var activity: RecordingActivity
    var body: some View {
        Text(L10n.format("Recording · %@", ScribeCore.TimeLabel.clock(activity.elapsed)))
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        // Set the bundled icon explicitly as well, so a locally built app updates its Dock tile immediately.
        if let url = Bundle.main.url(forResource: "Scribe", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = icon
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let model, model.recordingID != nil {
            let alert = NSAlert()
            alert.messageText = L10n.text("Stop recording and quit?")
            alert.informativeText = L10n.text("Your audio will be saved. You can transcribe it the next time you open Scribe.")
            alert.addButton(withTitle: L10n.text("Stop & Quit")); alert.addButton(withTitle: L10n.text("Keep Recording"))
            if alert.runModal() != .alertFirstButtonReturn { return .terminateCancel }
        }
        model?.finishBeforeQuit()
        return .terminateNow
    }
}

import ScribeCore
