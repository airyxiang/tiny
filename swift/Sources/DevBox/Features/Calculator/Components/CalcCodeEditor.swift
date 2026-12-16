import AppKit
import SwiftUI

enum CalcEditorStyle {
    static let background = NSColor(Theme.editorBackground)
    static let gutter = NSColor(Theme.panelOpaqueBackground)
    static let gutterText = NSColor(srgbRed: 0x78 / 255, green: 0x78 / 255, blue: 0x78 / 255, alpha: 1)
    static let selection = NSColor(srgbRed: 0x21 / 255, green: 0x42 / 255, blue: 0x83 / 255, alpha: 1)
    static let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
}

/// Line-number gutter (ports `ui/editor.py::LineNumberArea`): `#313335` fill, `#787878` centred numbers.
final class CalcLineNumberRuler: NSRulerView {
    private weak var textView: NSTextView?
    private var lineStarts = [0]

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        recomputeLines()
        updateThickness()
        scrollView.contentView.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        if let storage = textView.textStorage {
            center.addObserver(self, selector: #selector(textChanged), name: NSTextStorage.didProcessEditingNotification, object: storage)
        }
        center.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func textChanged() {
        recomputeLines()
        needsDisplay = true
        DispatchQueue.main.async { [weak self] in self?.updateThickness() }
    }

    @objc private func scrolled() { needsDisplay = true }

    private func recomputeLines() {
        guard let string = textView?.string as NSString? else { return }
        var starts = [0]
        let length = string.length
        var index = 0
        while index < length {
            let char = string.character(at: index)
            if char == 10 || char == 0x2029 {
                starts.append(index + 1)
            } else if char == 13 {
                if index + 1 < length, string.character(at: index + 1) == 10 { index += 1 }
                starts.append(index + 1)
            }
            index += 1
        }
        lineStarts = starts
    }

    private func updateThickness() {
        let digits = String(max(1, lineStarts.count)).count
        let digitWidth = ("9" as NSString).size(withAttributes: [.font: CalcEditorStyle.font]).width
        let thickness = ceil(10 + digitWidth * CGFloat(digits))
        if abs(ruleThickness - thickness) > 0.5 { ruleThickness = thickness }
    }

    private func paragraphIndex(containing location: Int) -> Int {
        var low = 0, high = lineStarts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lineStarts[mid] <= location { low = mid } else { high = mid - 1 }
        }
        return low
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        NSBezierPath(rect: bounds).setClip()
        CalcEditorStyle.gutter.setFill()
        bounds.fill()
        guard let textView, let layoutManager = textView.layoutManager, let container = textView.textContainer,
              let scrollView else { return }

        let visible = scrollView.contentView.bounds
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visible, in: container)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let length = (textView.string as NSString).length
        let origin = textView.textContainerOrigin
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: CalcEditorStyle.font, .foregroundColor: CalcEditorStyle.gutterText, .paragraphStyle: style,
        ]

        var index = paragraphIndex(containing: charRange.location)
        while index < lineStarts.count {
            let start = lineStarts[index]
            if start > NSMaxRange(charRange) { break }
            var lineRect: NSRect
            if start >= length {
                lineRect = layoutManager.extraLineFragmentRect
                if lineRect.isEmpty {
                    lineRect = NSRect(x: 0, y: 0, width: 1, height: layoutManager.defaultLineHeight(for: CalcEditorStyle.font))
                }
            } else {
                let glyph = layoutManager.glyphIndexForCharacter(at: start)
                lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
            let y = convert(NSPoint(x: 0, y: lineRect.minY + origin.y), from: textView).y
            ("\(index + 1)" as NSString).draw(
                in: NSRect(x: 0, y: y, width: bounds.width, height: lineRect.height),
                withAttributes: attributes
            )
            index += 1
        }
    }
}

/// Dark monospaced editor with optional line numbers (ports `ui/editor.py::CodeEditor`).
struct CalcCodeEditor: NSViewRepresentable {
    var text: String
    var revision: Int
    var isEditable = true
    var wraps = true
    var showsLineNumbers = true
    var onUserEdit: (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let textView = scroll.documentView as? NSTextView else { return scroll }
        let coordinator = context.coordinator
        coordinator.textView = textView

        textView.delegate = coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.font = CalcEditorStyle.font
        textView.textColor = showsLineNumbers ? .white : NSColor(Theme.translatedText)
        textView.drawsBackground = true
        textView.backgroundColor = showsLineNumbers ? CalcEditorStyle.background : NSColor(Theme.translation)
        textView.insertionPointColor = .white
        textView.selectedTextAttributes = [.backgroundColor: CalcEditorStyle.selection, .foregroundColor: NSColor.white]
        textView.textContainerInset = showsLineNumbers ? .zero : NSSize(width: 3, height: 5)
        textView.textContainer?.lineFragmentPadding = 0

        scroll.appearance = NSAppearance(named: .darkAqua)
        scroll.drawsBackground = true
        scroll.backgroundColor = textView.backgroundColor
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.scrollerKnobStyle = .light

        if showsLineNumbers {
            scroll.verticalRulerView = CalcLineNumberRuler(scrollView: scroll, textView: textView)
            scroll.hasVerticalRuler = true
            scroll.rulersVisible = true
        }

        coordinator.apply(text: text, revision: revision)
        coordinator.applyWrap(wraps, in: scroll)
        textView.isEditable = isEditable
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onUserEdit = onUserEdit
        coordinator.apply(text: text, revision: revision)
        coordinator.applyWrap(wraps, in: scroll)
        coordinator.textView?.isEditable = isEditable
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: NSTextView?
        var onUserEdit: (String) -> Void = { _ in }
        private var appliedRevision = Int.min
        private var appliedWrap: Bool?
        private var isApplying = false

        func apply(text: String, revision: Int) {
            guard appliedRevision != revision, let textView else { return }
            appliedRevision = revision
            isApplying = true
            textView.string = text
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
            textView.undoManager?.removeAllActions()
            isApplying = false
        }

        func applyWrap(_ wraps: Bool, in scroll: NSScrollView) {
            guard appliedWrap != wraps, let textView, let container = textView.textContainer else { return }
            appliedWrap = wraps
            let unlimited = CGFloat.greatestFiniteMagnitude
            if wraps {
                scroll.hasHorizontalScroller = false
                textView.isHorizontallyResizable = false
                textView.autoresizingMask = [.width]
                container.widthTracksTextView = true
                let width = max(1, scroll.contentSize.width)
                textView.frame.size.width = width
                container.containerSize = NSSize(width: width, height: unlimited)
            } else {
                scroll.hasHorizontalScroller = true
                scroll.autohidesScrollers = true
                textView.isHorizontallyResizable = true
                textView.autoresizingMask = []
                container.widthTracksTextView = false
                container.containerSize = NSSize(width: unlimited, height: unlimited)
                textView.maxSize = NSSize(width: unlimited, height: unlimited)
            }
            textView.needsLayout = true
            scroll.verticalRulerView?.needsDisplay = true
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplying, let textView else { return }
            onUserEdit(textView.string)
        }
    }
}
