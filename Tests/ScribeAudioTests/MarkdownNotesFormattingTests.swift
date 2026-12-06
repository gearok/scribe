import AppKit
import MarkdownEngine
import SwiftUI
import XCTest
@testable import Scribe

@MainActor
final class MarkdownNotesFormattingTests: XCTestCase {
    func testUnderlinePreservesUnicodeAndSurroundingTextAndTogglesOff() {
        let editor = NSTextView()
        editor.string = "Before Привет 👋 after"
        let selection = (editor.string as NSString).range(of: "Привет 👋")
        editor.setSelectedRange(selection)

        NotesUnderlineExtension.toggle(in: editor)
        XCTAssertEqual(editor.string, "Before <u>Привет 👋</u> after")
        NotesUnderlineExtension.toggle(in: editor)
        XCTAssertEqual(editor.string, "Before Привет 👋 after")
    }

    func testUnderlineAtCaretTogglesTheEnclosingSpanAndAtEmptyInsertionPoint() {
        let editor = NSTextView()
        editor.string = "<u>Hello</u> world"
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        NotesUnderlineExtension.toggle(in: editor)
        XCTAssertEqual(editor.string, "Hello world")

        editor.string = ""
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        NotesUnderlineExtension.toggle(in: editor)
        XCTAssertEqual(editor.string, "<u></u>")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 3, length: 0))
    }

    func testUnderlineWrapsEachSelectedParagraphAndPreservesAttributes() {
        let editor = NSTextView()
        editor.string = "First\n\nSecond"
        let metadata = NSAttributedString.Key("test.linkID")
        editor.textStorage?.addAttribute(metadata, value: "retained", range: NSRange(location: 0, length: 5))
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))

        NotesUnderlineExtension.toggle(in: editor)
        XCTAssertEqual(editor.string, "<u>First</u>\n\n<u>Second</u>")
        XCTAssertEqual(editor.textStorage?.attribute(metadata, at: 3, effectiveRange: nil) as? String, "retained")
        NotesUnderlineExtension.toggle(in: editor)
        XCTAssertEqual(editor.string, "First\n\nSecond")
    }

    func testStoredUnderlineRendersWithNestedBoldAndItalic() {
        let controller = MarkdownNotesEditorController()
        let html = MarkdownHTMLRenderer.html(
            from: "<u>**Привет** and *hello*</u>",
            extensions: controller.configuration.extensions
        )
        XCTAssertTrue(html.contains("<u><strong>Привет</strong> and <em>hello</em></u>"), html)
        XCTAssertEqual(NotesUnderlineExtension().contentAttributes(theme: .default)[.underlineStyle] as? Int,
                       NSUnderlineStyle.single.rawValue)
    }

    func testUnderlineAcrossAnExistingSpanDoesNotNestOrBreakItsMarkers() {
        let editor = NSTextView()
        editor.string = "One <u>two three</u> four"
        editor.setSelectedRange((editor.string as NSString).range(of: "three</u> four"))
        NotesUnderlineExtension.toggle(in: editor)
        XCTAssertEqual(editor.string, "One <u>two three four</u>")
        NotesUnderlineExtension.toggle(in: editor)
        XCTAssertEqual(editor.string, "One two three four")
    }

    func testEditorCommandsUpdateSavedMarkdownAndStayScopedToOneEditor() throws {
        func flushEditorUpdates() { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05)) }
        let controller = MarkdownNotesEditorController()
        let otherController = MarkdownNotesEditorController()
        XCTAssertNotEqual(controller.configuration.services.bus.applyBoldRequest,
                          otherController.configuration.services.bus.applyBoldRequest)
        XCTAssertNotEqual(controller.configuration.services.bus.applyHeadingRequest,
                          otherController.configuration.services.bus.applyHeadingRequest)
        var saved = "Hello world"
        let wrapper = NativeTextViewWrapper(
            text: Binding(get: { saved }, set: { saved = $0 }),
            configuration: controller.configuration,
            documentId: UUID().uuidString
        )
        let host = NSHostingView(rootView: wrapper)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        flushEditorUpdates()
        func textView(in view: NSView) -> NSTextView? {
            if let editor = view as? NSTextView { return editor }
            return view.subviews.lazy.compactMap { textView(in: $0) }.first
        }
        let editor = try XCTUnwrap(textView(in: host))
        editor.setSelectedRange(NSRange(location: 0, length: 5))
        NotificationCenter.default.post(name: try XCTUnwrap(controller.configuration.services.bus.applyBoldRequest), object: nil)
        flushEditorUpdates()
        XCTAssertEqual(saved, "**Hello** world")

        editor.setSelectedRange((editor.string as NSString).range(of: "world"))
        NotesUnderlineExtension.toggle(in: editor)
        flushEditorUpdates()
        XCTAssertEqual(saved, "**Hello** <u>world</u>")
        XCTAssertEqual(editor.textStorage?.attribute(.underlineStyle,
                        at: (editor.string as NSString).range(of: "world").location,
                        effectiveRange: nil) as? Int, NSUnderlineStyle.single.rawValue)

        let undo = try XCTUnwrap(editor.undoManager)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        flushEditorUpdates()
        XCTAssertEqual(saved, "**Hello** world")
        undo.redo()
        flushEditorUpdates()
        XCTAssertEqual(saved, "**Hello** <u>world</u>")
        undo.undo()
        flushEditorUpdates()
        XCTAssertEqual(saved, "**Hello** world")

        let before = saved
        NotificationCenter.default.post(name: try XCTUnwrap(otherController.configuration.services.bus.applyItalicRequest), object: nil)
        flushEditorUpdates()
        XCTAssertEqual(saved, before)

        editor.setSelectedRange((editor.string as NSString).range(of: "world"))
        NotificationCenter.default.post(name: try XCTUnwrap(controller.configuration.services.bus.applyItalicRequest), object: nil)
        flushEditorUpdates()
        XCTAssertEqual(saved, "**Hello** *world*")

        editor.setSelectedRange(NSRange(location: 0, length: 0))
        NotificationCenter.default.post(name: try XCTUnwrap(controller.configuration.services.bus.applyUnorderedListRequest), object: nil)
        flushEditorUpdates()
        XCTAssertEqual(saved, "- **Hello** *world*")

        editor.string = "Item"
        editor.setSelectedRange(NSRange(location: 0, length: 4))
        NotificationCenter.default.post(name: try XCTUnwrap(controller.configuration.services.bus.applyOrderedListRequest), object: nil)
        flushEditorUpdates()
        XCTAssertEqual(saved, "1. Item")

        editor.string = "Title"
        for level in 1...5 {
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            NotificationCenter.default.post(
                name: try XCTUnwrap(controller.configuration.services.bus.applyHeadingRequest),
                object: nil, userInfo: ["level": level]
            )
            flushEditorUpdates()
            XCTAssertEqual(saved, String(repeating: "#", count: level) + " Title")
        }
        NotificationCenter.default.post(
            name: try XCTUnwrap(otherController.configuration.services.bus.applyHeadingRequest),
            object: nil, userInfo: ["level": 1]
        )
        flushEditorUpdates()
        XCTAssertEqual(saved, "##### Title")
    }
}
