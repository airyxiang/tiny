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
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 400
        return cache
    }()

    static func image(for key: String) -> NSImage? { cache.object(forKey: key as NSString) }
    static func store(_ image: NSImage, for key: String) {
        let cost = image.representations.reduce(0) { $0 + $1.pixelsWide * $1.pixelsHigh * 4 }
        cache.setObject(image, forKey: key as NSString, cost: max(1, cost))
    }

    static func fileIcon(path: String) -> NSImage {
        let key = "file:\(path)"
        if let hit = image(for: key) { return hit }
        let icon = NSWorkspace.shared.icon(forFile: path)
        store(icon, for: key)
        return icon
    }
}

private struct ItemIcon: View {
    @EnvironmentObject var state: AppState
    let item: ClipboardItem
    let size: CGFloat
    @State private var image: NSImage?

    private var key: String {
        if let hash = item.contentHash, !hash.isEmpty { return "img:" + hash }
        return "id:\(item.id)"
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .task(id: key) { await load() }
    }

    private func load() async {
        switch item.contentType {
        case .image:
            if let hit = ThumbnailCache.image(for: key) { image = hit; return }
            let payload = await state.loadImagePayload(for: item)
            guard !Task.isCancelled else { return }
            let thumb = await Task.detached(priority: .utility) { ImageCodec.thumbnail(from: payload, maxSide: 96) }.value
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

private let tagFont = NSFont.systemFont(ofSize: 11)

private func tagWidth(_ text: String) -> CGFloat {
    ceil((text as NSString).size(withAttributes: [.font: tagFont]).width) + 12
}

private struct TagChip: View {
    let text: String
    let fill: Color
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Theme.cardText)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

struct HistoryCard: View {
    let item: ClipboardItem
    let selected: Bool
    let mode: HistoryViewMode

    var body: some View {
        let radius = Theme.radiusSM
        let hasIcon = ItemIcon.hasIcon(item)
        let reserved = max(item.pinned ? tagWidth("PIN") + 6 : 0, tagWidth(item.badge) + 6)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.cardColor(for: item.contentType, pinned: item.pinned))
            if selected {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.accent.opacity(50.0 / 255))
                RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.accent, lineWidth: 2)
            }
            HStack(alignment: .center, spacing: 6) {
                if hasIcon { ItemIcon(item: item, size: 44) }
                Text(item.preview(mode))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.cardSubtitle)
                    .lineLimit(mode == .cards ? 4 : 3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 2)
                    .padding(.trailing, reserved)
            }
            .padding(EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 8))
            if item.pinned {
                TagChip(text: "PIN", fill: Theme.accent.opacity(60.0 / 255))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 8))
            }
            TagChip(text: item.badge, fill: Color.black.opacity(25.0 / 255))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: mode == .list ? .topTrailing : .bottomTrailing)
                .padding(EdgeInsets(top: mode == .list ? 8 + 2 + 3 * 16 - 18 : 8, leading: 6, bottom: mode == .list ? 8 : 8 + 2, trailing: 8))
        }
        .padding(2)
    }
}

private struct EmptyStateCard: View {
    let message: String
    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Theme.radiusSM, style: .continuous)
                .fill(Color(red: 236 / 255, green: 239 / 255, blue: 241 / 255).opacity(150.0 / 255))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Theme.cardSubtitle)
                .padding(EdgeInsets(top: 10, leading: 6, bottom: 8, trailing: 8))
        }
        .padding(2)
    }
}

// MARK: - List / grid

struct HistoryList: View {
    @EnvironmentObject var state: AppState
    var focus: FocusState<FocusZone?>.Binding
    @State private var navigationColumns = 1

    private let itemHeight: CGFloat = 96

    var body: some View {
        GeometryReader { proxy in
            let layout = Self.layout(width: proxy.size.width - 16, mode: state.viewMode, minimal: state.minimalMode)
            let items = state.visibleItems
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: 0) {
                        if items.isEmpty {
                            EmptyStateCard(message: state.trimmedQuery.isEmpty ? "暂无剪贴板记录，复制内容后会自动出现在这里" : "未找到匹配项，试试其它关键词")
                                .frame(height: 72)
                                .padding(layout.padding / 2)
                        } else {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.itemWidth), spacing: layout.spacing), count: layout.columns), spacing: layout.spacing) {
                                ForEach(items) { item in
                                    HistoryCard(item: item, selected: state.selectedItemID == item.id, mode: state.viewMode)
                                        .frame(width: layout.itemWidth, height: itemHeight)
                                        .contentShape(Rectangle())
                                        .id(item.id)
                                        .onTapGesture { activate(item) }
                                        .simultaneousGesture(TapGesture(count: 2).onEnded { if !state.minimalMode { state.copyAndTouch(item) } })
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
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentSize.height > geo.containerSize.height + 1
                        && geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height - 48
                } action: { _, nearBottom in
                    if nearBottom { state.loadMoreIfNeeded() }
                }
                .onChange(of: state.selectedItemID) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.12)) { scroller.scrollTo(id) }
                }
            }
            .onChange(of: layout.columns, initial: true) { _, columns in navigationColumns = columns }
        }
        .padding(8)
        .surface()
        .focusable()
        .focusEffectDisabled()
        .focused(focus, equals: .list)
        .onKeyPress(phases: [.down, .repeat]) { state.handleListKey($0, columns: navigationColumns) }
    }

    struct Layout { var columns: Int; var itemWidth: CGFloat; var spacing: CGFloat; var padding: CGFloat }

    static func layout(width: CGFloat, mode: HistoryViewMode, minimal: Bool) -> Layout {
        let spacing: CGFloat
        let padding: CGFloat
        let candidates: [Int]
        if minimal { spacing = 4; padding = 12; candidates = [1] }
        else if mode == .list { spacing = 6; padding = 14; candidates = [1] }
        else { spacing = 10; padding = 24; candidates = [4, 3, 2, 1] }
        let available = max(1, width - padding)
        var chosen = candidates.last ?? 1
        for candidate in candidates {
            let w = floor((available - spacing * CGFloat(candidate - 1)) / CGFloat(candidate))
            if w >= 180 { chosen = candidate; break }
        }
        let itemWidth = max(1, floor((available - spacing * CGFloat(chosen - 1)) / CGFloat(chosen)))
        return Layout(columns: chosen, itemWidth: itemWidth, spacing: spacing, padding: padding)
    }

    private func activate(_ item: ClipboardItem) {
        state.focusZone = .list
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

    @ViewBuilder private func menu(for item: ClipboardItem) -> some View {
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

private struct FilterCheckbox: View {
    let title: String
    let checked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(checked ? Theme.accent : Color.white.opacity(0.10))
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(Color.white.opacity(checked ? 0 : 0.45), lineWidth: 1)
                    if checked { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) }
                }
                .frame(width: 12, height: 12)
                Text(title).foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(width: 64, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct FilterRow: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 30) {
            FilterCheckbox(title: UIStrings.text("全部", "All"), checked: state.typeFilters.isEmpty) { state.typeFilters = [] }
            ForEach(TypeFilter.allCases) { filter in
                FilterCheckbox(title: filter.title, checked: state.typeFilters.contains(filter)) { state.toggleFilter(filter) }
            }
            Spacer(minLength: 0)
            Button { state.toggleViewMode() } label: {
                Text(state.viewMode == .cards ? UIStrings.text("卡片", "Cards") : UIStrings.text("列表", "List"))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 22)
                    .background(state.viewMode == .list ? Color.white.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(HoverButtonStyle(radius: 4))
            .help(UIStrings.text("切换视图", "Switch view"))
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10).padding(.vertical, 6)
    }
}

// MARK: - Panel

struct HistoryPanel: View {
    @EnvironmentObject var state: AppState
    var focus: FocusState<FocusZone?>.Binding

    var body: some View {
        VStack(spacing: 10) {
            if state.minimalMode {
                SearchField(placeholder: UIStrings.text("搜索剪贴板...", "Search clipboard..."), focus: focus)
            } else {
                FilterRow()
            }
            HistoryList(focus: focus)
        }
    }
}
