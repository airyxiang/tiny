import AppKit
import CryptoKit
import Foundation
import SwiftUI

extension Notification.Name {
    static let devBoxSearchSelectAll = Notification.Name("DevBoxSearchSelectAll")
}

enum FocusZone: Hashable {
    case search, list, favorites
}

@MainActor final class AppState: ObservableObject {
    // MARK: Data
    @Published private(set) var items: [ClipboardItem] = [] { didSet { historyCache = nil } }
    @Published private(set) var favorites: [ClipboardItem] = [] { didSet { favoritesCache = nil } }
    @Published private(set) var mfa: [MFASecret] = []
    @Published private(set) var totalItemCount = 0
    @Published var windowVisible = false
    @Published var settings = AppSettings() {
        didSet {
            if !settings.mfaEnabled && oldValue.mfaEnabled { mfaSession.lock() }
            if settings.sensitiveKeywords != oldValue.sensitiveKeywords ||
                settings.sensitivePanelHidden != oldValue.sensitivePanelHidden {
                sensitiveMatcher = SensitiveMatcher(settings.sensitiveKeywords)
                invalidateLists()
            }
        }
    }

    // MARK: View state
    @Published var search = "" { didSet { scheduleSearch() } }
    @Published private var appliedQuery = "" { didSet { invalidateLists() } }
    private var searchTask: Task<Void, Never>?
    private var historyCache: [ClipboardItem]?
    private var favoritesCache: [ClipboardItem]?
    private var sensitiveMatcher = SensitiveMatcher([])
    @Published var typeFilters: Set<TypeFilter> = [] { didSet { historyCache = nil } }
    @Published var viewMode: HistoryViewMode = .cards
    @Published var minimalMode = false { didSet { invalidateLists() } }
    @Published var selectedItemID: Int64?
    @Published var selectedFavoriteID: Int64?
    @Published var focusZone: FocusZone = .search
    @Published var showSettings = false
    @Published var toast: String?
    @Published var publicIP = "IP: Hidden"
    @Published var windowPinned = true
    @Published var windowOpacity = 80 {
        didSet { WindowController.shared.setOpacity(Double(windowOpacity) / 100) }
    }

    /// Item shown in the detail/calculator panel. `detailRevision` bumps on every `showDetail` call.
    @Published private(set) var detailItem: ClipboardItem?
    private(set) var detailEditorOnly = false
    @Published private(set) var detailRevision = 0

    /// Pair of items to compare; presenting it opens the diff dialog.
    @Published var comparison: (left: ClipboardItem, right: ClipboardItem)?

    let database: Database
    let monitor: ClipboardMonitor
    let mfaSession: MFASession
    private var toastTask: Task<Void, Never>?
    private var savedViewMode: HistoryViewMode = .cards
    private var isLoadingMore = false
    private var pendingPage = false

    init(database: Database, monitor: ClipboardMonitor = ClipboardMonitor(), mfaSession: MFASession? = nil) {
        self.mfaSession = mfaSession ?? MFASession()
        self.mfaSession.onLock = { [weak monitor] in monitor?.clearCodeIfCurrent() }
        self.monitor = monitor
        self.database = database
        reloadSettings()
        windowPinned = settings.windowPinned
        reload()
        monitor.onItem = { [weak self] item in self?.record(item) }
        monitor.onChange = { [weak self] in Task { @MainActor in self?.evaluateSensitiveState() } }
        monitor.start()
        evaluateSensitiveState()
    }

    deinit { monitor.stop() }

    // MARK: Loading

    func reload() {
        items = (try? database.loadItems(limit: settings.maxItems)) ?? []
        totalItemCount = (try? database.count()) ?? items.count
        reloadFavorites()
        reloadMFA()
    }

    func reloadFavorites() { favorites = (try? database.loadItems(favorites: true)) ?? [] }
    func reloadMFA() { mfa = (try? database.loadMFA()) ?? [] }

    func reloadSettings() {
        settings = AppSettings.load(from: database)
        UIStrings.language = settings.language
        NSApp?.appearance = settings.appearance.nativeAppearance
        windowOpacity = settings.windowOpacity
        evaluateSensitiveState()
        refreshDetailVisibility()
    }

    var hasMoreItems: Bool { totalItemCount > items.count }

    /// Infinite scroll: fetch the next page when no search is active.
    func loadMoreIfNeeded() {
        guard !isLoadingMore, hasMoreItems, trimmedQuery.isEmpty else { return }
        if isRecording { pendingPage = true; return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let known = Set(items.map(\.id))
        let more = ((try? database.loadItems(limit: settings.maxItems, offset: items.count)) ?? []).filter { !known.contains($0.id) }
        items.append(contentsOf: more)
        totalItemCount = (try? database.count()) ?? totalItemCount
    }

    // MARK: Derived lists

    var trimmedQuery: String { search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private func invalidateLists() {
        historyCache = nil
        favoritesCache = nil
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        if trimmedQuery.isEmpty { applySearch(); return }
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.applySearch()
        }
    }

    private func applySearch() {
        searchTask?.cancel()
        searchTask = nil
        let query = trimmedQuery
        if appliedQuery != query {
            appliedQuery = query
            if minimalMode { selectedItemID = visibleItems.first?.id }
        }
    }

    var visibleItems: [ClipboardItem] {
        if let historyCache { return historyCache }
        let query = appliedQuery
        let result = items.filter { item in
            (minimalMode || typeFilters.isEmpty || typeFilters.contains { $0.includes(item.contentType) }) &&
                !isHidden(item) && (query.isEmpty || Self.matches(item, query: query))
        }
        historyCache = result
        return result
    }

    var visibleFavorites: [ClipboardItem] {
        if let favoritesCache { return favoritesCache }
        let query = appliedQuery
        let result = favorites.filter {
            !isHidden($0) && (minimalMode || query.isEmpty || Self.matchesFavorite($0, query: query))
        }
        favoritesCache = result
        return result
    }

    static func matches(_ item: ClipboardItem, query: String) -> Bool {
        if item.isTextual, item.searchText.contains(query) { return true }
        if !item.tags.isEmpty, item.searchTags.contains(query) { return true }
        return item.contentType.rawValue.lowercased().contains(query)
    }

    static func matchesFavorite(_ item: ClipboardItem, query: String) -> Bool {
        if !item.tags.isEmpty, item.searchTags.contains(query) { return true }
        return item.isTextual && item.searchText.contains(query)
    }

    func isHidden(_ item: ClipboardItem) -> Bool {
        settings.sensitivePanelHidden && item.matchesSensitive(sensitiveMatcher)
    }

    var isListEmpty: Bool { visibleItems.isEmpty }

    // MARK: Recording

    private var lastRecord: Task<Void, Never>?
    private var isRecording = false

    @discardableResult
    func record(_ incoming: ClipboardItem) -> Task<Void, Never> {
        let task = Task { [weak self, previous = lastRecord] in
            await previous?.value
            guard let self, !incoming.content.isEmpty else { return }
            await self.persist(incoming)
        }
        lastRecord = task
        return task
    }

    private func persist(_ incoming: ClipboardItem) async {
        isRecording = true
        defer {
            isRecording = false
            if pendingPage {
                pendingPage = false
                loadMoreIfNeeded()
            }
        }
        let revision = detailRevision
        let missing = items.filter {
            $0.contentType == incoming.contentType && $0.isTextual && ($0.contentHash ?? "").isEmpty
        }
        let (hash, legacy) = await Task.detached(priority: .userInitiated) {
            (Self.sha256(incoming.content), missing.map { ($0.id, Self.sha256($0.content)) })
        }.value
        if !legacy.isEmpty {
            let hashes = Dictionary(uniqueKeysWithValues: legacy)
            items = items.map { item in
                var copy = item
                if let value = hashes[item.id] { copy.contentHash = value }
                return copy
            }
        }

        let database = self.database
        var item: ClipboardItem
        if let index = items.firstIndex(where: { $0.contentType == incoming.contentType && $0.contentHash == hash }) {
            item = items.remove(at: index)
            item.timestamp = Date()
            items.insert(item, at: 0)
            await Task.detached(priority: .userInitiated) { [item] in
                try? database.refreshTimestamp(item)
            }.value
        } else {
            let matcher = sensitiveMatcher
            let saved = await Task.detached(priority: .userInitiated) { () -> (ClipboardItem, String?, Bool)? in
                var next = incoming
                next.contentHash = hash
                let normalized = next.isTextual && !matcher.isEmpty ? next.content.lowercased() : nil
                let sensitive = normalized.map { matcher.matches(normalized: $0) } ?? false
                next.encrypted = sensitive
                next.timestamp = Date()
                guard let id = try? database.save(next) else { return nil }
                next.id = id
                if next.contentType == .image {
                    next = ClipboardItem(id: id, content: "", contentType: .image, timestamp: next.timestamp,
                                         tags: next.tags, pinned: next.pinned, encrypted: false, contentHash: hash)
                }
                return (next, normalized, sensitive)
            }.value
            guard let (next, normalized, sensitive) = saved else {
                showToast(UIStrings.text("未能安全保存剪贴板内容", "Could not save clipboard content securely"))
                return
            }
            item = next
            if let normalized { item.cacheSensitivity(normalized, matcher: matcher, matches: sensitive) }
            items.insert(item, at: 0)
            totalItemCount += 1
            var removed: [Int64] = []
            while items.count > settings.maxItems, let index = items.lastIndex(where: { !$0.pinned }) {
                let id = items.remove(at: index).id
                removed.append(id)
                if selectedItemID == id { selectedItemID = nil }
            }
            if !removed.isEmpty {
                let count = await Task.detached { [removed] in
                    try? database.removeItems(removed)
                }.value
                if let count { totalItemCount -= count }
                else { reload() }
            }
        }
        if !minimalMode, revision == detailRevision { showDetail(item) }
    }

    func touch(_ item: ClipboardItem) {
        guard var current = items.first(where: { $0.id == item.id }) else { return }
        var reordered = items.filter { $0.id != item.id }
        current.timestamp = Date()
        try? database.update(current)
        let pinnedCount = reordered.filter(\.pinned).count
        reordered.insert(current, at: current.pinned ? 0 : min(pinnedCount, reordered.count))
        items = reordered
    }

    func pin(_ item: ClipboardItem) { setPinned(true, for: item) }

    func setPinned(_ pinned: Bool, for item: ClipboardItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }), items[index].pinned != pinned else { return }
        var updated = items[index]
        updated.pinned = pinned
        guard (try? database.update(updated)) != nil else {
            showToast(UIStrings.text("置顶状态保存失败", "Could not save pin status"))
            return
        }
        var reordered = items
        reordered[index] = updated
        reordered.sort { lhs, rhs in
            lhs.pinned == rhs.pinned ? lhs.timestamp > rhs.timestamp : lhs.pinned
        }
        items = reordered
    }

    // MARK: Detail panel

    func showDetail(_ item: ClipboardItem?, editorOnly: Bool = false) {
        detailEditorOnly = editorOnly
        if let item, isHidden(item) { detailItem = nil } else { detailItem = item }
        detailRevision += 1
    }

    private func refreshDetailVisibility() {
        if let detailItem, isHidden(detailItem) { showDetail(nil) }
    }

    /// Image payload (history items keep it in `clipboard_blobs`, favorites inline).
    func imagePayload(for item: ClipboardItem) -> String {
        if !item.content.isEmpty { return item.content }
        return ((try? database.imagePayload(item.id)) ?? nil) ?? ""
    }

    private let payloadCache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 12
        return cache
    }()

    func loadImagePayload(for item: ClipboardItem) async -> String {
        if !item.content.isEmpty { return item.content }
        let key = (item.contentHash ?? "") as NSString
        if key.length > 0, let cached = payloadCache.object(forKey: key) { return cached as String }
        let payload = await Task.detached(priority: .userInitiated) { [database] in
            (try? database.imagePayload(item.id)) ?? ""
        }.value
        if key.length > 0 && !payload.isEmpty {
            payloadCache.setObject(payload as NSString, forKey: key, cost: payload.utf8.count)
        }
        return payload
    }

    // MARK: Selection

    func select(_ item: ClipboardItem) {
        selectedItemID = item.id
        if !minimalMode { showDetail(item) }
    }

    func selectFavorite(_ item: ClipboardItem) {
        selectedFavoriteID = item.id
        showDetail(item, editorOnly: true)
    }

    var selectedItem: ClipboardItem? { visibleItems.first { $0.id == selectedItemID } }
    var selectedFavorite: ClipboardItem? { visibleFavorites.first { $0.id == selectedFavoriteID } }

    func moveSelection(by offset: Int) {
        let list = visibleItems
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == selectedItemID }
        let next = current.map { min(max($0 + offset, 0), list.count - 1) } ?? (offset >= 0 ? 0 : list.count - 1)
        select(list[next])
        if next >= list.count - 3 { loadMoreIfNeeded() }
    }

    /// Moves by whole rows in a grid with `columns` columns, keeping the column; stays put past the first/last row.
    func moveSelection(rows: Int, columns: Int) {
        let list = visibleItems
        guard !list.isEmpty else { return }
        guard let current = list.firstIndex(where: { $0.id == selectedItemID }) else {
            select(rows >= 0 ? list[0] : list[list.count - 1])
            return
        }
        let columns = max(1, columns)
        let targetRow = current / columns + rows
        guard targetRow >= 0, targetRow <= (list.count - 1) / columns else { return }
        let next = min(targetRow * columns + current % columns, list.count - 1)
        select(list[next])
        if next >= list.count - 3 { loadMoreIfNeeded() }
    }

    func moveFavoriteSelection(by offset: Int) {
        let list = visibleFavorites
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == selectedFavoriteID }
        let next = current.map { min(max($0 + offset, 0), list.count - 1) } ?? 0
        selectFavorite(list[next])
    }

    // MARK: Copy / paste

    private func writeToPasteboard(_ item: ClipboardItem) {
        let board = monitor.board
        board.clearContents()
        switch item.contentType {
        case .image:
            if let image = ImageCodec.image(from: imagePayload(for: item)) { board.writeObjects([image]) }
        case .file:
            let urls = item.localPaths.map { URL(fileURLWithPath: $0) }
            if urls.isEmpty { board.setString(item.content, forType: .string) } else { board.writeObjects(urls as [NSURL]) }
        case .url:
            board.setString(item.content, forType: .string)
        case .text:
            board.setString(item.content, forType: .string)
        }
    }

    /// Writes `item` to the pasteboard without re-recording it. Optionally pastes into the previous app.
    func copy(_ item: ClipboardItem, paste: Bool = false) {
        monitor.performWithoutCapture { writeToPasteboard(item) }
        if paste { WindowController.shared.paste() }
    }

    /// Double-click / Shift+Enter on history: copy, move to top, toast.
    func copyAndTouch(_ item: ClipboardItem) {
        copy(item)
        touch(item)
        showToast("复制成功")
    }

    func pasteItem(_ item: ClipboardItem) { copy(item, paste: true) }

    func copyFavorite(_ item: ClipboardItem, paste: Bool) {
        copy(item, paste: paste)
        if !paste { showToast("复制成功") }
    }

    func copyPlain(_ item: ClipboardItem) {
        monitor.performWithoutCapture { setText(item.content) }
        showToast("复制成功")
    }

    func pastePlain(_ item: ClipboardItem) {
        monitor.performWithoutCapture { setText(item.content) }
        WindowController.shared.paste()
    }

    private func setText(_ text: String) {
        monitor.board.clearContents()
        monitor.board.setString(text, forType: .string)
    }

    enum CleanKind { case trim, jsonPretty, jsonMinify }

    func applyTextClean(_ item: ClipboardItem, kind: CleanKind) {
        let source = item.content
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        switch kind {
        case .trim:
            let cleaned = TextClean.normalizeWhitespace(source)
            if cleaned == source { showToast("没有多余空白可清理", duration: 1.5); return }
            setText(cleaned) // captured on purpose: the cleaned text becomes a new history entry
            showToast("已复制清洗结果", duration: 1.6)
        case .jsonPretty, .jsonMinify:
            let result = kind == .jsonPretty ? TolerantJSON.pretty(source) : TolerantJSON.minify(source)
            if result.parsedSegments == 0 { showToast("未找到可解析的 JSON 片段", duration: 1.8); return }
            setText(result.text)
            let label = kind == .jsonPretty ? "美化" : "压缩"
            if result.fullyParsed {
                showToast("已复制 JSON \(label)结果", duration: 1.6)
            } else {
                showToast("已处理 \(result.parsedSegments) 段，\(result.failedSegments) 段保留原样", duration: 2.2)
            }
        }
    }

    func clearClipboard() {
        monitor.performWithoutCapture { monitor.board.clearContents() }
    }

    // MARK: Compare

    func compare(draggedID: Int64, onto target: ClipboardItem) {
        guard let dragged = items.first(where: { $0.id == draggedID }) else { showToast("找不到对应剪贴板条目", duration: 1.8); return }
        guard dragged.isTextual, target.isTextual else {
            showToast("仅支持文本类条目对比（\(dragged.contentType.rawValue) vs \(target.contentType.rawValue)）", duration: 2)
            return
        }
        comparison = (dragged, target)
    }

    // MARK: Sensitive indicator

    private var indicatorTask: Task<Void, Never>?

    func evaluateSensitiveState() {
        indicatorTask?.cancel()
        let indicator = SensitiveIndicatorController.shared
        indicator.hide()
        guard settings.sensitiveIndicatorEnabled, !sensitiveMatcher.isEmpty,
              let snapshot = SensitiveClipboardSnapshot(monitor.board) else { return }
        indicatorTask = Task { [weak self, sensitiveMatcher] in
            let matches = await Task.detached(priority: .userInitiated) { [text = snapshot.text] in
                sensitiveMatcher.matchingKeywords(in: text)
            }.value
            guard !Task.isCancelled, let self, snapshot.isCurrent, !matches.isEmpty else { return }
            indicator.show(corner: self.settings.sensitiveIndicatorCorner, matches: matches) { [weak self] in
                // A click can arrive before the monitor detects the next copy.
                guard snapshot.isCurrent else { return }
                self?.clearClipboard()
            }
        }
    }

    // MARK: Mode toggles

    func toggleMinimal() {
        if minimalMode {
            minimalMode = false
            viewMode = savedViewMode
        } else {
            savedViewMode = viewMode
            minimalMode = true
            viewMode = .list
        }
        search = ""
        selectedItemID = nil
        WindowController.shared.applyMode(minimal: minimalMode)
        focusZone = .search
        if minimalMode { selectedItemID = visibleItems.first?.id }
        // Wait for the new mode's search field to replace the previous one.
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .devBoxSearchSelectAll, object: nil)
        }
    }

    func toggleViewMode() {
        guard !minimalMode else { return }
        viewMode = viewMode == .cards ? .list : .cards
    }

    func toggleFilter(_ filter: TypeFilter) {
        if typeFilters.contains(filter) { typeFilters.remove(filter) } else { typeFilters.insert(filter) }
    }

    func setPinned(_ pinned: Bool) {
        windowPinned = pinned
        WindowController.shared.setPinned(pinned)
        try? database.setSetting(AppSettings.keys.windowPinned, pinned ? "1" : "0")
    }

    // MARK: Toast

    func showToast(_ message: String, duration: Double = 2) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            if self?.toast == message { self?.toast = nil }
        }
    }

    // MARK: Public IP

    func fetchPublicIP() {
        guard publicIP != "IP: Loading..." else { return }
        publicIP = "IP: Loading..."
        Task { @MainActor [weak self] in
            let result = await Self.lookupPublicIP()
            self?.publicIP = result
        }
    }

    private static func lookupPublicIP() async -> String {
        guard let url = URL(string: "https://api4.ipify.org?format=json") else { return "IP: Unavailable" }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ip = payload["ip"] as? String, !ip.isEmpty else { return "IP: Unavailable" }
        if let location = URL(string: "https://ipwho.is/\(ip)"),
           let (locationData, _) = try? await URLSession.shared.data(from: location),
           let info = try? JSONSerialization.jsonObject(with: locationData) as? [String: Any],
           (info["success"] as? Bool) != false,
           let country = info["country"] as? String, !country.isEmpty {
            return "IP: \(ip) (\(country))"
        }
        return "IP: \(ip)"
    }

    // MARK: Keyboard

    func focusFirstCandidate() {
        applySearch()
        guard let first = visibleItems.first else { return }
        select(first)
        focusZone = .list
    }

    func moveMinimalSelection(by offset: Int) {
        applySearch()
        moveSelection(by: offset)
    }

    func copyMinimalSelection() {
        applySearch()
        if let item = selectedItem ?? visibleItems.first { copy(item) }
    }

    /// Search field key handling. Returns true when the key was consumed.
    func handleSearchKey(_ press: KeyPress) -> KeyPress.Result {
        if minimalMode {
            switch press.key {
            case .downArrow: moveMinimalSelection(by: 1)
            case .upArrow: moveMinimalSelection(by: -1)
            case .return: copyMinimalSelection()
            case .escape: WindowController.shared.hide()
            default: return .ignored
            }
            return .handled
        }
        if press.key == .upArrow || press.key == .return { applySearch() }
        switch press.key {
        case .downArrow:
            focusFirstCandidate()
            return .handled
        case .upArrow:
            guard !visibleFavorites.isEmpty else { return .handled }
            focusZone = .favorites
            selectFavorite(visibleFavorites[0])
            return .handled
        case .escape:
            if !search.isEmpty { search = ""; return .handled }
            WindowController.shared.hide()
            return .handled
        default:
            return .ignored
        }
    }

    func handleListKey(_ press: KeyPress, columns: Int = 1) -> KeyPress.Result {
        switch press.key {
        case .leftArrow: moveSelection(by: -1); return .handled
        case .rightArrow: moveSelection(by: 1); return .handled
        case .upArrow: moveSelection(rows: -1, columns: columns); return .handled
        case .downArrow: moveSelection(rows: 1, columns: columns); return .handled
        case .escape: WindowController.shared.hide(); return .handled
        case .return:
            if minimalMode { copyMinimalSelection(); return .handled }
            guard let item = selectedItem else { return .handled }
            if press.modifiers.contains(.shift) {
                if !minimalMode, settings.shiftEnterPlain, item.isTextual { copyPlain(item) } else { copyAndTouch(item) }
            } else if !minimalMode, item.isTextual, press.modifiers.contains(.option) {
                pastePlain(item)
            } else {
                pasteItem(item)
            }
            return .handled
        default:
            let blocked: EventModifiers = [.command, .control]
            if press.modifiers.isDisjoint(with: blocked), isPrintable(press.characters) {
                search += press.characters
                focusZone = .search
                return .handled
            }
            return .ignored
        }
    }

    func handleFavoritesKey(_ press: KeyPress) -> KeyPress.Result {
        switch press.key {
        case .leftArrow: moveFavoriteSelection(by: -1); return .handled
        case .rightArrow: moveFavoriteSelection(by: 1); return .handled
        case .upArrow: moveFavoriteSelection(by: -1); return .handled
        case .downArrow:
            let list = visibleFavorites
            if let index = list.firstIndex(where: { $0.id == selectedFavoriteID }), index < list.count - 1 {
                moveFavoriteSelection(by: 1)
            } else {
                focusZone = .search
            }
            return .handled
        case .escape: WindowController.shared.hide(); return .handled
        case .return:
            guard let item = selectedFavorite else { return .handled }
            copyFavorite(item, paste: !press.modifiers.contains(.shift))
            return .handled
        default: return .ignored
        }
    }

    private func isPrintable(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value) }
    }

    nonisolated static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
