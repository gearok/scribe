import AppKit
import MarkdownEngine
import SwiftUI

/// Owns the Markdown editor configuration used by the notes view.
@MainActor
final class MarkdownNotesEditorController: ObservableObject {
    let configuration = MarkdownEditorConfiguration()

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
