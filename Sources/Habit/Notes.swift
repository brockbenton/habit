import SwiftUI
import AppKit

/// A single plain-text file (default: todo.md) that the Notes tab edits in place.
/// The file is the source of truth, so other editors can open it too.
final class NoteStore: ObservableObject {
    @Published var text = ""
    @Published private(set) var url: URL

    private static let pathKey = "notePath"
    private var lastModified: Date?
    private var dirty = false
    private var loadFailed = false
    private var saveTask: DispatchWorkItem?

    init() {
        if let path = UserDefaults.standard.string(forKey: Self.pathKey) {
            url = URL(fileURLWithPath: path)
        } else {
            url = Store.directory.appendingPathComponent("todo.md")
        }
        load()
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.reloadIfChangedOnDisk()
        }
        nc.addObserver(forName: NSApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.flush()
        }
        nc.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.flush()
        }
    }

    // MARK: Loading

    private func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private func load() {
        saveTask?.cancel()
        dirty = false
        loadFailed = false
        guard FileManager.default.fileExists(atPath: url.path) else {
            text = ""
            lastModified = nil
            return
        }
        guard let data = try? Data(contentsOf: url), let string = String(data: data, encoding: .utf8) else {
            // Don't risk overwriting something we couldn't read.
            loadFailed = true
            text = "Couldn't read \(url.path) as UTF-8 text."
            return
        }
        text = string
        lastModified = modificationDate()
    }

    /// Picks up edits made in another app (e.g. CotEditor) while Habit was in the background.
    private func reloadIfChangedOnDisk() {
        guard !dirty, let modified = modificationDate(), modified != lastModified else { return }
        load()
    }

    // MARK: Saving

    /// Called by the editor on every keystroke.
    func edited(_ newText: String) {
        guard !loadFailed, newText != text else { return }
        text = newText
        dirty = true
        saveTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.flush() }
        saveTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: task)
    }

    func flush() {
        saveTask?.cancel()
        guard dirty, !loadFailed else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.data(using: .utf8)?.write(to: url, options: .atomic)
            lastModified = modificationDate()
            dirty = false
        } catch {
            NSSound.beep()
        }
    }

    // MARK: Choosing the file

    func chooseFile() {
        flush()
        let panel = NSOpenPanel()
        panel.message = "Choose the Markdown or text file to edit"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = url.deletingLastPathComponent()
        guard panel.runModal() == .OK, let picked = panel.url else { return }
        url = picked
        UserDefaults.standard.set(picked.path, forKey: Self.pathKey)
        load()
    }

    func revealInFinder() {
        flush()
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }
}

struct NotesView: View {
    @EnvironmentObject private var notes: NoteStore

    var body: some View {
        VStack(spacing: 0) {
            PlainTextEditor(text: notes.text) { notes.edited($0) }
            HStack(spacing: 6) {
                Image(systemName: "doc.text")
                    .font(.system(size: 10))
                Text(notes.url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(notes.url.path)
                Spacer()
                Menu {
                    Button("Choose File\u{2026}") { notes.chooseFile() }
                    Button("Show in Finder") { notes.revealInFinder() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 18)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Todo file options")
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 16)
            .padding(.vertical, 5)
        }
    }
}

/// A plain-text NSTextView: monospaced, undo, find bar, no smart-quote rewriting.
struct PlainTextEditor: NSViewRepresentable {
    let text: String
    var inset: CGFloat = 12
    var fontSize: CGFloat = 13
    /// Grows with its content instead of scrolling (one line when empty).
    var autoHeight = false
    /// Take keyboard focus (and scroll into view) when created. Off for notes restored at launch.
    var autofocus = true
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange, fontSize: fontSize) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll: NSScrollView
        if autoHeight {
            let auto = AutoHeightScrollView()
            let t = NSTextView()
            t.isVerticallyResizable = true
            t.isHorizontallyResizable = false
            t.autoresizingMask = [.width]
            t.textContainer?.widthTracksTextView = true
            auto.documentView = t
            auto.hasVerticalScroller = false
            scroll = auto
        } else {
            scroll = NSTextView.scrollableTextView()
        }
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        let tv = scroll.documentView as! NSTextView
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        tv.textColor = .labelColor
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: inset, height: inset)
        tv.string = text
        MarkdownHighlighter.apply(to: tv, size: fontSize)
        (scroll as? AutoHeightScrollView)?.remeasure()
        if autofocus { DispatchQueue.main.async { tv.window?.makeFirstResponder(tv) } }
        if autoHeight && autofocus {
            // Opened inside a page scroll view: if the box would land below the fold,
            // glide the page just far enough to show it, in step with the row expanding.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak scroll] in
                (scroll as? AutoHeightScrollView)?.revealInPage()
            }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onChange = onChange
        let tv = scroll.documentView as! NSTextView
        // Only replace when the file was reloaded from disk, never mid-typing.
        if tv.string != text {
            tv.string = text
            MarkdownHighlighter.apply(to: tv, size: fontSize)
            tv.undoManager?.removeAllActions()
            (scroll as? AutoHeightScrollView)?.remeasure()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void
        let fontSize: CGFloat
        init(onChange: @escaping (String) -> Void, fontSize: CGFloat) {
            self.onChange = onChange
            self.fontSize = fontSize
        }

        /// Return on a list line starts the next item; Return on an empty item ends the list.
        func textView(_ tv: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)), !tv.hasMarkedText() else { return false }
            let ns = tv.string as NSString
            let caret = tv.selectedRange()
            guard caret.length == 0 else { return false }
            let line = ns.lineRange(for: NSRange(location: caret.location, length: 0))
            let lineText = ns.substring(with: line).trimmingCharacters(in: .newlines)
            guard let m = Self.listItem.firstMatch(in: lineText, range: NSRange(location: 0, length: (lineText as NSString).length))
            else { return false }
            let prefixEnd = line.location + m.range.length
            guard caret.location >= prefixEnd else { return false }
            let lineNS = lineText as NSString
            let indent = lineNS.substring(with: m.range(at: 1))
            var marker = lineNS.substring(with: m.range(at: 2))
            let box = m.range(at: 3).location != NSNotFound
            let rest = lineNS.substring(from: m.range.length).trimmingCharacters(in: .whitespaces)

            if rest.isEmpty {
                // Empty item: drop the marker and leave a plain blank line.
                let range = NSRange(location: line.location, length: lineNS.length)
                if tv.shouldChangeText(in: range, replacementString: "") {
                    tv.replaceCharacters(in: range, with: "")
                    tv.didChangeText()
                }
                return true
            }
            if let n = Int(marker.dropLast()), let last = marker.last { marker = "\(n + 1)\(last)" }
            tv.insertText("\n" + indent + marker + " " + (box ? "[ ] " : ""), replacementRange: caret)
            return true
        }

        // indent, marker, optional checkbox
        private static let listItem = try! NSRegularExpression(
            pattern: #"^([ \t]*)([-*+]|\d+[.)])[ \t]+(\[[ xX]\][ \t]+)?"#)

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if !tv.hasMarkedText() { MarkdownHighlighter.apply(to: tv, size: fontSize) }
            if let auto = tv.enclosingScrollView as? AutoHeightScrollView {
                auto.remeasure()
                // Keep the caret visible as the box grows past the bottom of the window.
                DispatchQueue.main.async { tv.scrollRangeToVisible(tv.selectedRange()) }
            }
            onChange(tv.string)
        }
    }
}

/// Colors Markdown syntax in place. Only attributes change, never the text itself.
enum MarkdownHighlighter {
    private static func font(weight: NSFont.Weight = .regular, italic: Bool = false, size: CGFloat) -> NSFont {
        let f = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        guard italic else { return f }
        let d = f.fontDescriptor.withSymbolicTraits(.italic)
        return NSFont(descriptor: d, size: size) ?? f
    }

    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = [.anchorsMatchLines]) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let heading = re(#"^(#{1,6})[ \t]+.*$"#)
    private static let quote = re(#"^>.*$"#)
    private static let bullet = re(#"^[ \t]*([-*+]|\d+[.)])[ \t]"#)
    private static let todoOpen = re(#"^[ \t]*[-*+][ \t](\[ \])"#)
    private static let todoDone = re(#"^[ \t]*[-*+][ \t](\[[xX]\])(.*)$"#)
    private static let rule = re(#"^[ \t]*([-*_])([ \t]*\1){2,}[ \t]*$"#)
    private static let bold = re(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let italic = re(#"(?<![*_\w])([*_])(?![\s*_])(.+?)(?<![\s*_])\1(?![*_\w])"#)
    private static let code = re(#"`[^`\n]+`"#)
    private static let link = re(#"\[[^\]\n]+\]\([^)\n]+\)"#)
    private static let fence = re(#"^```.*?(^```|\z)"#, [.anchorsMatchLines, .dotMatchesLineSeparators])

    static func apply(to tv: NSTextView, size: CGFloat = 13) {
        let base = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        guard let storage = tv.textStorage else { return }
        let ns = storage.string as NSString
        let all = NSRange(location: 0, length: ns.length)
        let str = storage.string

        func each(_ r: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            r.enumerateMatches(in: str, range: all) { m, _, _ in if let m { body(m) } }
        }
        func set(_ attrs: [NSAttributedString.Key: Any], _ range: NSRange) {
            if range.location != NSNotFound { storage.addAttributes(attrs, range: range) }
        }

        storage.beginEditing()
        storage.setAttributes([.font: base, .foregroundColor: NSColor.labelColor], range: all)

        each(heading) { m in
            let level = m.range(at: 1).length
            let sz: CGFloat = level == 1 ? 18 : level == 2 ? 16 : 14
            set([.font: font(weight: .bold, size: sz + size - 13), .foregroundColor: NSColor.systemOrange], m.range)
        }
        each(quote) { m in set([.foregroundColor: NSColor.secondaryLabelColor, .font: font(italic: true, size: size)], m.range) }
        each(rule) { m in set([.foregroundColor: NSColor.tertiaryLabelColor], m.range) }
        each(bullet) { m in set([.foregroundColor: NSColor.controlAccentColor, .font: font(weight: .bold, size: size)], m.range(at: 1)) }
        each(todoOpen) { m in set([.foregroundColor: NSColor.systemPink, .font: font(weight: .bold, size: size)], m.range(at: 1)) }
        each(todoDone) { m in
            set([.foregroundColor: NSColor.systemGreen, .font: font(weight: .bold, size: size)], m.range(at: 1))
            set([.foregroundColor: NSColor.secondaryLabelColor,
                 .strikethroughStyle: NSUnderlineStyle.single.rawValue], m.range(at: 2))
        }
        each(bold) { m in set([.font: font(weight: .bold, size: size)], m.range) }
        each(italic) { m in set([.font: font(italic: true, size: size)], m.range) }
        each(link) { m in set([.foregroundColor: NSColor.systemBlue, .underlineStyle: NSUnderlineStyle.single.rawValue], m.range) }
        each(code) { m in
            set([.foregroundColor: NSColor.systemPurple, .backgroundColor: NSColor.labelColor.withAlphaComponent(0.07)], m.range)
        }
        each(fence) { m in
            set([.font: base, .foregroundColor: NSColor.systemPurple, .strikethroughStyle: 0,
                 .underlineStyle: 0, .backgroundColor: NSColor.labelColor.withAlphaComponent(0.05)], m.range)
        }
        storage.endEditing()
        tv.typingAttributes = [.font: base, .foregroundColor: NSColor.labelColor]
    }
}

/// A scroll view that reports its text's height as its intrinsic size, so SwiftUI
/// lays it out one line tall when empty and grows it as you type.
final class AutoHeightScrollView: NSScrollView {
    private(set) var measuredHeight: CGFloat = 20

    /// Smoothly scrolls the enclosing page by the minimum needed to show this view's
    /// final (post-expansion) frame. Does nothing if it's already fully visible.
    func revealInPage(margin: CGFloat = 16, headerHeight: CGFloat = 42) {
        var ancestor = superview
        while let v = ancestor, !(v is NSClipView) { ancestor = v.superview }
        guard let clip = ancestor as? NSClipView, let doc = clip.documentView,
              let page = clip.enclosingScrollView, doc.isFlipped else { return }
        // The frame is mid-animation, so use the settled height; the top edge doesn't move.
        // Keep the habit's own row (just above the box) in view along with the box.
        let top = convert(bounds, to: doc).minY - headerHeight
        let bottom = convert(bounds, to: doc).minY + measuredHeight
        let visible = clip.bounds
        var y = visible.origin.y
        if bottom - top + 2 * margin > visible.height || top - margin < visible.minY {
            y = top - margin
        } else if bottom + margin > visible.maxY {
            y = bottom + margin - visible.height
        }
        y = max(0, y)
        guard abs(y - visible.origin.y) > 0.5 else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clip.animator().setBoundsOrigin(NSPoint(x: visible.origin.x, y: y))
        }, completionHandler: { page.reflectScrolledClipView(clip) })
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: measuredHeight)
    }

    func remeasure() {
        guard let tv = documentView as? NSTextView,
              let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        lm.ensureLayout(for: tc)
        let line = tv.font.map { lm.defaultLineHeight(for: $0) } ?? 16
        let h = ceil(max(lm.usedRect(for: tc).height, line) + tv.textContainerInset.height * 2)
        if abs(h - measuredHeight) > 0.5 {
            measuredHeight = h
            invalidateIntrinsicContentSize()
        }
    }

    override func layout() {
        super.layout()
        remeasure()
    }
}
