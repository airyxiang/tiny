import AppKit
import Foundation

/// Polls `NSPasteboard` (no change notification exists) and turns changes into `ClipboardItem`s.
/// Capture order mirrors the Python manager: local files, remote URLs, image, text.
final class ClipboardMonitor {
    var onItem: ((ClipboardItem) -> Void)?
    /// Fires on every pasteboard change, including ones this app caused itself.
    var onChange: (() -> Void)?

    private let encoder = DispatchQueue(label: "DevBox.capture", qos: .userInitiated)
    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var suppressDepth = 0

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Runs `action` and swallows the pasteboard change it causes so it is not re-recorded.
    func performWithoutCapture(_ action: () -> Void) {
        suppressDepth += 1
        action()
        lastChangeCount = NSPasteboard.general.changeCount
        suppressDepth -= 1
        onChange?()
    }

    private func poll() {
        let board = NSPasteboard.general
        guard board.changeCount != lastChangeCount else { return }
        lastChangeCount = board.changeCount
        onChange?()
        guard suppressDepth == 0 else { return }
        // Snapshot the pasteboard on main. Serialize conversion so text cannot overtake an image.
        let snapshot = Self.snapshot(board)
        encoder.async { [weak self] in
            guard let item = snapshot() else { return }
            DispatchQueue.main.async { [weak self] in self?.onItem?(item) }
        }
    }

    private static func snapshot(_ board: NSPasteboard) -> () -> ClipboardItem? {
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return { make(urls.map(\.path).joined(separator: "\n"), .file) }
        }
        let hasImage = board.canReadObject(forClasses: [NSImage.self], options: nil)
        if !hasImage, let urls = board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            return { make(urls.map(\.absoluteString).joined(separator: "\n"), .url) }
        }
        let image = hasImage ? NSImage(pasteboard: board) : nil
        let text = board.string(forType: .string)
        return {
            if let image, let png = ImageCodec.pngData(from: image) {
                return make(png.base64EncodedString(), .image)
            }
            if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return make(text, .text)
            }
            return nil
        }
    }

    private static func make(_ content: String, _ type: ClipboardContentType) -> ClipboardItem {
        ClipboardItem(id: 0, content: content, contentType: type, timestamp: Date(), tags: [], pinned: false, encrypted: false, contentHash: nil)
    }
}
