import AppKit
import MarkdownEngine
import SwiftUI

/// Owns the editor-specific notification bus used by the notes formatting bar.
/// Unique notification names keep formatting commands scoped to this editor.
@MainActor
final class MarkdownNotesEditorController: ObservableObject {
    let configuration: MarkdownEditorConfiguration

    private let boldRequest: Notification.Name
    private let italicRequest: Notification.Name
    private let unorderedListRequest: Notification.Name
    private let orderedListRequest: Notification.Name

    init() {
        let scope = UUID().uuidString
        boldRequest = Notification.Name("scribe.notes.\(scope).bold")
        italicRequest = Notification.Name("scribe.notes.\(scope).italic")
        unorderedListRequest = Notification.Name("scribe.notes.\(scope).unordered-list")
        orderedListRequest = Notification.Name("scribe.notes.\(scope).ordered-list")

        let bus = MarkdownEditorBus(
            applyBoldRequest: boldRequest,
            applyItalicRequest: italicRequest,
            applyUnorderedListRequest: unorderedListRequest,
            applyOrderedListRequest: orderedListRequest
        )
        configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus)
        )
    }

    func toggleBold() { post(boldRequest) }
    func toggleItalic() { post(italicRequest) }
    func toggleBulletedList() { post(unorderedListRequest) }
    func toggleNumberedList() { post(orderedListRequest) }

    func placeholder(_ text: String, fontSize: CGFloat) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize),
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]
        )
    }

    private func post(_ name: Notification.Name) {
        NotificationCenter.default.post(name: name, object: nil)
    }
}

struct MarkdownNotesFormattingBar: View {
    @ObservedObject var controller: MarkdownNotesEditorController

    var body: some View {
        HStack(spacing: 4) {
            formattingButton("Bold", systemImage: "bold", action: controller.toggleBold)
            formattingButton("Italic", systemImage: "italic", action: controller.toggleItalic)
            Divider().frame(height: 18).padding(.horizontal, 4)
            formattingButton("Bulleted List", systemImage: "list.bullet", action: controller.toggleBulletedList)
            formattingButton("Numbered List", systemImage: "list.number", action: controller.toggleNumberedList)
            Spacer()
        }
    }

    private func formattingButton(
        _ title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .help(L10n.text(title))
        .accessibilityLabel(L10n.text(title))
    }
}
