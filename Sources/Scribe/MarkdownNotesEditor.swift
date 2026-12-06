import AppKit
import MarkdownEngine
import SwiftUI

/// Owns the Markdown editor configuration and commands for one notes view.
@MainActor
final class MarkdownNotesEditorController: ObservableObject {
    enum Format: String, CaseIterable {
        case italic, bold, underline, unorderedList, orderedList

        var title: String {
            switch self {
            case .italic: return "Italic"
            case .bold: return "Bold"
            case .underline: return "Underline"
            case .unorderedList: return "Bulleted List"
            case .orderedList: return "Numbered List"
            }
        }

        var symbol: String {
            switch self {
            case .italic: return "italic"
            case .bold: return "bold"
            case .underline: return "underline"
            case .unorderedList: return "list.bullet"
            case .orderedList: return "list.number"
            }
        }
    }

    @Published var isFocused = false
    let configuration: MarkdownEditorConfiguration
    private let requests: [Format: Notification.Name]
    private let headingRequest: Notification.Name

    init() {
        let scope = UUID().uuidString
        headingRequest = Notification.Name("scribe.notes.\(scope).heading")
        requests = Dictionary(uniqueKeysWithValues: Format.allCases.map {
            ($0, Notification.Name("scribe.notes.\(scope).\($0.rawValue)"))
        })
        let bus = MarkdownEditorBus(
            applyBoldRequest: requests[.bold],
            applyItalicRequest: requests[.italic],
            applyHeadingRequest: headingRequest,
            applyUnorderedListRequest: requests[.unorderedList],
            applyOrderedListRequest: requests[.orderedList]
        )
        configuration = MarkdownEditorConfiguration(
            services: MarkdownEditorServices(bus: bus),
            heightBehavior: .fitsContent,
            extensions: [NotesUnderlineExtension()]
        )
    }

    func apply(_ format: Format) {
        // Toolbar buttons keep the editor as first responder. Never apply a
        // command to the title, a search field, or a parked notes editor.
        guard let editor = activeEditor else { return }
        if format == .underline {
            NotesUnderlineExtension.toggle(in: editor)
        } else if let request = requests[format] {
            NotificationCenter.default.post(name: request, object: nil)
        }
    }

    func applyHeading(level: Int) {
        guard (1...5).contains(level), activeEditor != nil else { return }
        NotificationCenter.default.post(name: headingRequest, object: nil, userInfo: ["level": level])
    }

    private var activeEditor: NSTextView? {
        guard isFocused,
              let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
              editor.delegate is NativeTextViewCoordinator else { return nil }
        return editor
    }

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

struct NotesHeadingMenu: View {
    @ObservedObject var controller: MarkdownNotesEditorController

    var body: some View {
        Menu {
            ForEach(1...5, id: \.self) { level in
                Button(L10n.format("Heading %d", level) + " (H\(level))") {
                    controller.applyHeading(level: level)
                }
            }
        } label: {
            Label(L10n.text("Heading Style"), systemImage: "textformat")
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .help(L10n.text("Heading Style"))
        .disabled(!controller.isFocused)
        .focusable(false)
    }
}

/// Markdown has no standard underline syntax. Preserve it as inline HTML,
/// rendered by the engine's extension seam and retained in the saved Markdown.
struct NotesUnderlineExtension: MarkdownExtension {
    private static let spans = try! NSRegularExpression(pattern: "<u>[^\\r\\n]*?</u>")
    private static let markers = try! NSRegularExpression(pattern: "</?u>")

    var id: String { "scribe.underline" }
    var inline: InlineSyntax? {
        InlineSyntax(open: "<u>", close: "</u>", requiresNonEmptyContent: false)
    }

    func contentAttributes(theme: MarkdownEditorTheme) -> [NSAttributedString.Key: Any] {
        [.underlineStyle: NSUnderlineStyle.single.rawValue]
    }

    func html(childrenHTML: String) -> String { "<u>\(childrenHTML)</u>" }

    @MainActor
    static func toggle(in editor: NSTextView) {
        guard editor.isEditable, let storage = editor.textStorage else { return }
        let text = editor.string as NSString
        var range = editor.selectedRange()
        guard range.location != NSNotFound, NSMaxRange(range) <= text.length else { return }

        // A caret or selection inside an existing span toggles that span off.
        let matches = spans.matches(in: editor.string, range: NSRange(location: 0, length: text.length))
        if let span = matches.first(where: {
            range.location >= $0.range.location && NSMaxRange(range) <= NSMaxRange($0.range)
        }) {
            let content = NSRange(location: span.range.location + 3, length: span.range.length - 7)
            replace(in: editor, range: span.range, with: storage.attributedSubstring(from: content),
                    selection: NSRange(location: content.location - 3, length: content.length))
            return
        }

        // Apply to the word at the caret, like the engine's bold/italic commands.
        if range.length == 0 {
            (editor.string as NSString).enumerateSubstrings(
                in: NSRange(location: 0, length: text.length), options: .byWords
            ) { _, word, _, stop in
                if range.location >= word.location && range.location <= NSMaxRange(word) {
                    range = word
                    stop.pointee = true
                }
            }
        }

        // Avoid nested/half-open underline spans when a selection crosses an
        // existing underlined passage. Include and normalize that whole span.
        for span in matches where NSIntersectionRange(span.range, range).length > 0 {
            range = NSUnionRange(range, span.range)
        }

        let selected = storage.attributedSubstring(from: range)
        let lines = selected.string.components(separatedBy: .newlines)
        let remove = lines.filter { !$0.isEmpty }.allSatisfy { $0.hasPrefix("<u>") && $0.hasSuffix("</u>") }
            && lines.contains { !$0.isEmpty }
        let replacement = NSMutableAttributedString()
        var offset = 0
        // Wrap each line separately because inline Markdown spans cannot cross
        // paragraph boundaries. Carry retained attributes (including link IDs).
        for (index, line) in lines.enumerated() {
            if index > 0 {
                replacement.append(selected.attributedSubstring(from: NSRange(location: offset, length: 1)))
                offset += 1
            }
            let length = (line as NSString).length
            let lineRange = NSRange(location: offset, length: length)
            if remove, !line.isEmpty {
                replacement.append(selected.attributedSubstring(from: NSRange(location: offset + 3, length: length - 7)))
            } else if !line.isEmpty || range.length == 0 {
                let content = NSMutableAttributedString(attributedString: selected.attributedSubstring(from: lineRange))
                for marker in markers.matches(in: line, range: NSRange(location: 0, length: length)).reversed() {
                    content.deleteCharacters(in: marker.range)
                }
                replacement.append(NSAttributedString(string: "<u>", attributes: editor.typingAttributes))
                replacement.append(content)
                replacement.append(NSAttributedString(string: "</u>", attributes: editor.typingAttributes))
            }
            offset += length
        }
        replace(in: editor, range: range, with: replacement, selection: range.length == 0
            ? NSRange(location: range.location + 3, length: 0)
            : NSRange(location: range.location, length: replacement.length))
    }

    @MainActor
    private static func replace(in editor: NSTextView, range: NSRange,
                                with replacement: NSAttributedString, selection: NSRange) {
        guard let storage = editor.textStorage else { return }
        let previous = storage.attributedSubstring(from: range)
        let previousSelection = editor.selectedRange()
        let undo = editor.undoManager
        // Register a complete editor edit so undo/redo also goes through the
        // Markdown engine's change delegate and updates the saved text binding.
        undo?.disableUndoRegistration()
        guard editor.shouldChangeText(in: range, replacementString: replacement.string) else {
            undo?.enableUndoRegistration()
            return
        }
        storage.replaceCharacters(in: range, with: replacement)
        editor.didChangeText()
        editor.setSelectedRange(selection)
        undo?.enableUndoRegistration()
        let changedRange = NSRange(location: range.location, length: replacement.length)
        undo?.registerUndo(withTarget: editor) { target in
            replace(in: target, range: changedRange, with: previous, selection: previousSelection)
        }
        undo?.setActionName(L10n.text("Underline"))
    }
}

struct NotesFormattingButton: View {
    @ObservedObject var controller: MarkdownNotesEditorController
    let format: MarkdownNotesEditorController.Format

    var body: some View {
        Button(L10n.text(format.title), systemImage: format.symbol) { controller.apply(format) }
            .labelStyle(.iconOnly)
            .help(L10n.text(format.title))
            .disabled(!controller.isFocused)
            .focusable(false)
    }
}
