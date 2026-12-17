import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Preview text helpers (ports of `_truncate_preview` / `_truncate_multiline_preview`)

enum HistoryPreview {
    static func truncate(_ text: String, maxChars: Int = 220) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > maxChars else { return clean }
        return String(clean.prefix(maxChars - 1)).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) + "…"
    }

    static func multiline(_ text: String, maxChars: Int = 220, maxLines: Int = 4) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "" }
        var lines: [String] = []
        for line in clean.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let candidate = line.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            if candidate.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            lines.append(candidate)
            if lines.count >= maxLines { break }
        }
        if lines.isEmpty { lines = [clean] }
        return truncate(lines.joined(separator: "\n"), maxChars: maxChars)
    }

    @MainActor static func subtitle(for item: ClipboardItem, mode: HistoryViewMode) -> String {
        let maxChars = mode == .cards ? 300 : 900
        let maxLines = mode == .cards ? 4 : 3
        switch item.contentType {
        case .image:
            return "Image"
        case .text:
            return multiline(item.content, maxChars: maxChars, maxLines: maxLines)
        case .url, .file:
            let paths = item.localPaths
            let source = paths.isEmpty ? item.content.trimmingCharacters(in: .whitespacesAndNewlines) : paths.joined(separator: "\n")
            return multiline(source, maxChars: maxChars, maxLines: maxLines)
        }
    }
}

// MARK: - Thumbnails / icons

@MainActor enum ThumbnailCache {
    private static let cache: NSCache<NSString, ImageCodec.Thumbnail> = {
        let cache = NSCache<NSString, ImageCodec.Thumbnail>()
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 400
        return cache
    }()

    static func image(for key: String) -> ImageCodec.Thumbnail? { cache.object(forKey: key as NSString) }
    static func store(_ image: ImageCodec.Thumbnail, for key: String) {
        let cost = image.image.representations.reduce(0) { $0 + $1.pixelsWide * $1.pixelsHigh * 4 }
        cache.setObject(image, forKey: key as NSString, cost: max(1, cost))
    }

    static func fileIcon(path: String) -> ImageCodec.Thumbnail {
        let key = "file:\(path)"
        if let hit = image(for: key) { return hit }
        let icon = ImageCodec.Thumbnail(NSWorkspace.shared.icon(forFile: path))
        store(icon, for: key)
        return icon
    }
}

private struct ItemIcon: View {
    @EnvironmentObject var state: AppState
    let item: ClipboardItem
    let size: CGFloat
    @State private var image: ImageCodec.Thumbnail?

    private var key: String {
        if let hash = item.contentHash, !hash.isEmpty { return "img:" + hash }
        return "id:\(item.id)"
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image.image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        }
        .frame(width: item.contentType == .image ? nil : size, height: size)
        .frame(maxWidth: item.contentType == .image ? .infinity : size)
        .background(item.contentType == .image && !state.minimalMode ? Color.black.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .overlay(alignment: .bottomTrailing) {
            if !state.minimalMode, let dimensions = image?.dimensions {
                Text(dimensions).foregroundStyle(.white).font(.system(size: 10).monospacedDigit())
                    .padding(3).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
            }
        }
        .task(id: key) { await load() }
    }

    private func load() async {
        switch item.contentType {
        case .image:
            if let hit = ThumbnailCache.image(for: key) { image = hit; return }
            let payload = await state.loadImagePayload(for: item)
            guard !Task.isCancelled else { return }
            let thumb = await Task.detached(priority: .utility) { ImageCodec.thumbnailInfo(from: payload, maxSide: 384) }.value
            guard !Task.isCancelled else { return }
            if let thumb { ThumbnailCache.store(thumb, for: key); image = thumb }
        case .file, .url:
            if let path = item.localPaths.first { image = ThumbnailCache.fileIcon(path: path) }
        case .text:
            image = nil
        }
    }

    @MainActor static func hasIcon(_ item: ClipboardItem) -> Bool {
        switch item.contentType {
        case .image: true
        case .file, .url: !item.localPaths.isEmpty
        case .text: false
        }
    }
}

// MARK: - Card

struct HistoryCard: View {
    @EnvironmentObject private var state: AppState
    let item: ClipboardItem
    let selected: Bool
    let mode: HistoryViewMode
    let activate: () -> Void
    let favorite: () -> Void
    @State private var hovering = false

    var body: some View {
        if state.minimalMode {
            HStack(spacing: 8) {
                if ItemIcon.hasIcon(item) {
                    ItemIcon(item: item, size: item.contentType == .image ? 40 : 24)
                }
                if item.contentType != .image {
                    Text(item.preview(.list))
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(selected ? Theme.accent.opacity(0.20) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .onTapGesture(perform: activate)
        } else {
            regularCard
        }
    }

    private var regularCard: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous)
        let palette = Theme.palette(item.contentType)
        let actions = selected || hovering
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: 8) {
                if ItemIcon.hasIcon(item) {
                    ItemIcon(item: item, size: item.contentType == .image ? 56 : 36)
                }
                if item.contentType != .image {
                    Text(item.preview(mode))
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 5) {
                Image(systemName: item.contentType.systemImage).foregroundStyle(palette.tint)
                Text(item.contentType.title).foregroundStyle(palette.tint)
                Text("·")
                Text(item.timestamp, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                    .environment(\.locale, Locale(identifier: UIStrings.text("zh_CN", "en_US")))
                Spacer(minLength: 0)
                if item.pinned && !actions {
                    Image(systemName: "pin.fill").foregroundStyle(Theme.accent)
                }
            }
            .font(.system(size: 11))
            .lineLimit(1)
            .foregroundStyle(Theme.textSecondary)
            .padding(.trailing, actions ? (state.settings.favoritesEnabled ? 78 : 52) : 0)
            .frame(height: 25)
        }
        .padding(.leading, 13).padding(.trailing, 9).padding(.top, 7).padding(.bottom, 3)
        .background(hovering ? Theme.surface : .clear, in: shape)
        .background(palette.fill, in: shape)
        .overlay(alignment: .leading) {
            Capsule().fill(palette.tint).frame(width: 3).padding(.vertical, 9).padding(.leading, 4)
        }
        .overlay(shape.strokeBorder(selected ? Theme.accent : Theme.border, lineWidth: selected ? 2 : 1))
        .contentShape(shape)
        .onTapGesture(perform: activate)
        .simultaneousGesture(TapGesture(count: 2).onEnded { state.copyAndTouch(item) })
        .overlay(alignment: .bottomTrailing) {
            if actions {
                HStack(spacing: 0) {
                    PanelAction(icon: "doc.on.doc", title: UIStrings.text("复制", "Copy"), confirmsCopy: true) { state.copy(item) }
                    PanelAction(icon: item.pinned ? "pin.fill" : "pin",
                                title: item.pinned ? UIStrings.text("取消置顶", "Unpin") : UIStrings.text("置顶", "Pin"),
                                active: item.pinned) { state.setPinned(!item.pinned, for: item) }
                    if state.settings.favoritesEnabled {
                        PanelAction(icon: "star", title: UIStrings.text("添加收藏", "Add favorite"), action: favorite)
                    }
                }
                .padding(.trailing, 7).padding(.bottom, 3)
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.10), value: hovering)
        .animation(.easeOut(duration: 0.12), value: selected)
    }
}

private struct EmptyStateCard: View {
    let message: String
    var body: some View {
        Text(message).font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - List / grid

struct HistoryList: View {
    @EnvironmentObject var state: AppState
    var focus: FocusState<FocusZone?>.Binding
    @State private var navigationColumns = 1
    @State private var visibleRect = CGRect.zero

    private struct ScrollMetrics: Equatable {
        let visibleRect: CGRect
        let nearBottom: Bool
    }

    @State private var favoriteItem: ClipboardItem?
    private var itemHeight: CGFloat {
        state.minimalMode ? 48 : (state.viewMode == .cards ? 97 : 96)
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = Self.layout(width: proxy.size.width, mode: state.viewMode, minimal: state.minimalMode)
            let items = state.visibleItems
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: 0) {
                        if items.isEmpty {
                            EmptyStateCard(message: state.trimmedQuery.isEmpty ? UIStrings.text("暂无剪贴板记录，复制内容后会自动出现在这里", "Copy something to start your history") : UIStrings.text("未找到匹配项，试试其它关键词", "No matches. Try another search."))
                                .frame(height: 72)
                                .padding(layout.padding / 2)
                        } else {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.itemWidth), spacing: layout.spacing), count: layout.columns), spacing: layout.spacing) {
                                ForEach(items) { item in
                                    HistoryCard(item: item, selected: state.selectedItemID == item.id, mode: state.viewMode,
                                                activate: { activate(item) }, favorite: { favoriteItem = item })
                                        .frame(width: layout.itemWidth, height: itemHeight)
                                        .id(item.id)
                                        .onDrag { NSItemProvider(object: "item-id:\(item.id)" as NSString) }
                                        .onDrop(of: [.plainText], isTargeted: nil) { providers in handleDrop(providers, onto: item) }
                                        .contextMenu { menu(for: item) }
                                }
                            }
                            .padding(.horizontal, layout.padding / 2)
                            .padding(.vertical, layout.padding / 2)
                            .animation(.easeInOut(duration: 0.2), value: items.map(\.id))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.automatic)
                .onScrollGeometryChange(for: ScrollMetrics.self) { geo in
                    ScrollMetrics(
                        visibleRect: geo.visibleRect,
                        nearBottom: geo.contentSize.height > geo.containerSize.height + 1
                            && geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height - 48
                    )
                } action: { old, new in
                    visibleRect = new.visibleRect
                    if !old.nearBottom && new.nearBottom { state.loadMoreIfNeeded() }
                }
                .onChange(of: state.selectedItemID) { _, id in
                    guard let id, let index = items.firstIndex(where: { $0.id == id }) else { return }
                    if visibleRect.isEmpty {
                        scroller.scrollTo(id)
                    } else if let anchor = layout.scrollAnchor(index: index, itemHeight: itemHeight, visibleRect: visibleRect) {
                        scroller.scrollTo(id, anchor: anchor)
                    }
                }
            }
            .onChange(of: layout.columns, initial: true) { _, columns in navigationColumns = columns }
        }
        .padding(5)
        .contentShape(Rectangle())
        .contextMenu { regularModeButton }
        .sheet(item: $favoriteItem) { item in
            AddFavoriteDialog(itemID: item.id).environmentObject(state)
        }
        .focusable()
        .focusEffectDisabled()
        .focused(focus, equals: .list)
        .onKeyPress(phases: [.down, .repeat]) { state.handleListKey($0, columns: navigationColumns) }
    }

    struct Layout {
        var columns: Int
        var itemWidth: CGFloat
        var spacing: CGFloat
        var padding: CGFloat

        func scrollAnchor(index: Int, itemHeight: CGFloat, visibleRect: CGRect) -> UnitPoint? {
            let top = padding / 2 + CGFloat(index / columns) * (itemHeight + spacing)
            if top < visibleRect.minY { return .top }
            if top + itemHeight > visibleRect.maxY { return .bottom }
            return nil
        }
    }

    static func layout(width: CGFloat, mode: HistoryViewMode, minimal: Bool) -> Layout {
        let spacing: CGFloat
        let padding: CGFloat
        let candidates: [Int]
        if minimal { spacing = 1; padding = 8; candidates = [1] }
        else if mode == .list { spacing = 6; padding = 14; candidates = [1] }
        else { spacing = 8; padding = 8; candidates = [4, 3, 2, 1] }
        let available = max(1, width - padding)
        var chosen = candidates.last ?? 1
        for candidate in candidates {
            let w = floor((available - spacing * CGFloat(candidate - 1)) / CGFloat(candidate))
            if w >= 226 { chosen = candidate; break }
        }
        let itemWidth = max(1, floor((available - spacing * CGFloat(chosen - 1)) / CGFloat(chosen)))
        return Layout(columns: chosen, itemWidth: itemWidth, spacing: spacing, padding: padding)
    }

    private func activate(_ item: ClipboardItem) {
        state.focusZone = state.minimalMode ? .search : .list
        state.select(item)
        if state.minimalMode { state.copy(item) }
    }

    private func handleDrop(_ providers: [NSItemProvider], onto target: ClipboardItem) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, let id = FavoriteTag.itemID(fromPayload: text), id != target.id else { return }
            Task { @MainActor in state.compare(draggedID: id, onto: target) }
        }
        return true
    }

    @ViewBuilder private var regularModeButton: some View {
        if state.minimalMode {
            Button(UIStrings.text("返回常规模式", "Return to Regular Mode")) { state.toggleMinimal() }
        }
    }

    @ViewBuilder private func menu(for item: ClipboardItem) -> some View {
        if state.minimalMode {
            regularModeButton
            Divider()
        }
        Button(UIStrings.text("以纯文本复制", "Copy as plain text")) { state.copyPlain(item) }.disabled(!item.isTextual)
        Button(UIStrings.text("以纯文本粘贴", "Paste as plain text")) { state.pastePlain(item) }.disabled(!item.isTextual)
        if item.isTextual {
            Divider()
            Button(UIStrings.text("JSON 美化", "Pretty-print JSON")) { state.applyTextClean(item, kind: .jsonPretty) }
            Button(UIStrings.text("JSON 压缩", "Minify JSON")) { state.applyTextClean(item, kind: .jsonMinify) }
            Button(UIStrings.text("去除多余空白", "Trim whitespace")) { state.applyTextClean(item, kind: .trim) }
        }
    }
}

// MARK: - Filter row

struct FilterRow: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                filter(UIStrings.text("全部", "All") + " (\(state.totalItemCount))", icon: "square.grid.2x2", selected: state.typeFilters.isEmpty) {
                    state.typeFilters = []
                }
                ForEach([TypeFilter.text, .link, .image, .object]) { type in
                    filter(type.title, icon: type.symbol, selected: state.typeFilters.contains(type)) { state.toggleFilter(type) }
                }
            }
            .padding(3)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 2) {
                PanelAction(icon: "rectangle.grid.3x2", title: UIStrings.text("卡片", "Cards"), active: state.viewMode == .cards) {
                    if state.viewMode != .cards { state.toggleViewMode() }
                }
                PanelAction(icon: "list.bullet", title: UIStrings.text("列表", "List"), active: state.viewMode == .list) {
                    if state.viewMode != .list { state.toggleViewMode() }
                }
            }
        }
    }

    private func filter(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.system(size: 13, weight: selected ? .medium : .regular))
            .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 10).frame(height: 26)
            .background(selected ? Theme.controlHover : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
