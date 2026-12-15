import SwiftUI

/// Home and the conversation each own their editor and insertion point.
@MainActor struct ChatInput: NSViewRepresentable {
    @Binding var text: String
    let focus: Int
    let submit: () -> Void
    private static let font = NSFont.systemFont(ofSize: 17)

    final class Editor: NSTextView {
        var edit: ((String) -> Void)?
        var submit: (() -> Void)?
        private var focusRequest: Int?
        private let history = UndoManager()
        override var undoManager: UndoManager? { history }

        func setupUndo() {
            allowsUndo = true
            // TextKit can finish an undo group without calling didChangeText.
            for event in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(self, selector: #selector(historyChanged), name: event, object: history)
            }
        }

        @objc private func historyChanged(_ notification: Notification) { edit?(string) }

        override func didChangeText() {
            super.didChangeText()
            edit?(string)
        }

        override func keyDown(with event: NSEvent) {
            // Let the input method commit marked text before treating Return as Send.
            guard !hasMarkedText(), event.keyCode == 36 || event.keyCode == 76 else {
                super.keyDown(with: event)
                return
            }
            if event.modifierFlags.contains(.shift) {
                insertNewline(nil)
            } else if !event.isARepeat {
                submit?()
            }
        }

        func display(_ value: String) {
            guard string != value, !hasMarkedText() else { return }
            // A sent message or a different chat must not reappear with Undo.
            breakUndoCoalescing()
            history.removeAllActions()
            string = value
            let end = NSRange(location: value.utf16.count, length: 0)
            setSelectedRange(end)
            scrollRangeToVisible(end)
        }

        func requestFocus(_ request: Int) {
            guard request != focusRequest else { return }
            focusRequest = request
            focusIfVisible()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focusIfVisible()
        }

        private func focusIfVisible() {
            guard let window, window.attachedSheet == nil, window.firstResponder !== self else { return }
            window.makeFirstResponder(self)
        }
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        let editor = Editor(frame: .zero)
        editor.isRichText = false
        editor.importsGraphics = false
        editor.drawsBackground = false
        editor.font = Self.font
        editor.textColor = NSColor(Ink.primary)
        editor.insertionPointColor = NSColor(Ink.blue)
        editor.setupUndo()
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainerInset = .zero
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.setAccessibilityLabel("Ask Luma anything")
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? Editor else { return }
        editor.edit = { text = $0 }
        editor.submit = { [weak editor] in
            submit()
            editor?.display(text)
        }
        editor.display(text)
        editor.requestFocus(focus)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let font = Self.font
        let line = ceil(font.ascender - font.descender + font.leading)
        // Account for the empty line after Shift-Return. Longer drafts scroll.
        let value = text.hasSuffix("\n") ? text + "\u{200B}" : text
        let bounds = (value as NSString).boundingRect(with: CGSize(width: width, height: line * 5),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return CGSize(width: width, height: max(line, min(ceil(bounds.height), line * 5)))
    }
}
