import AppKit
import MarkdownEngine
import SwiftUI

/// Owns the Markdown editor configuration used by the notes view.
@MainActor
final class MarkdownNotesEditorController: ObservableObject {
    // Let the page own scrolling so the title and note share the same native
    // scrollbar at the detail column's edge, just like the transcript.
    let configuration = MarkdownEditorConfiguration(heightBehavior: .fitsContent)

    func placeholder(_ text: String, fontSize: CGFloat) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize),
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]
        )
    }

}
