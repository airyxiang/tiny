import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FlowLayout: Layout {
    var hSpacing: CGFloat = 8
    var vSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { y += rowHeight + vSpacing; x = 0; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + hSpacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - hSpacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}

private enum TagPrompt: Identifiable {
    case add(itemID: Int64)
    case rename(ClipboardItem)

    var id: String {
        switch self {
        case .add(let itemID): "add-\(itemID)"
        case .rename(let item): "rename-\(item.id)"
        }
    }
}

struct FavoritesSection: View {
    @EnvironmentObject var state: AppState
    @State private var prompt: TagPrompt?
    @State private var dropTargeted = false

    private static let itemIDType = UTType(FavoriteTag.dragTypeIdentifier) ?? .data

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(UIStrings.text("收藏夹", "Favorites")).font(.system(size: 13)).foregroundStyle(.white)
            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        if state.visibleFavorites.isEmpty {
                            Text(UIStrings.text("拖动历史记录到此处收藏", "Drag history items here to favorite them"))
                                .font(.system(size: 12)).foregroundStyle(Theme.textMuted)
                                .frame(maxWidth: .infinity, minHeight: 36)
                        } else {
                            FlowLayout(hSpacing: 8, vSpacing: 6) {
                                ForEach(state.visibleFavorites) { item in chip(item).id(item.id) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(8)
                }
                .frame(minHeight: 64)
                .surface()
                .overlay(RoundedRectangle(cornerRadius: Theme.sectionRadius, style: .continuous).stroke(Theme.accent, lineWidth: dropTargeted ? 2 : 0))
                .onChange(of: state.selectedFavoriteID) { _, id in
                    if let id { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) } }
                }
            }
            .onDrop(of: [.plainText, .utf8PlainText, Self.itemIDType], isTargeted: $dropTargeted, perform: handleDrop)
        }
        .sheet(item: $prompt) { current in
            switch current {
            case .add(let itemID):
                FavoriteTagDialog(title: UIStrings.text("添加收藏标签", "Add favorite tag"), label: UIStrings.text("请输入收藏标签（最多20字符）：", "Enter a favorite tag (up to 20 characters):"), initial: "") { tag in
                    state.addFavorite(itemID: itemID, tag: tag)
                }
            case .rename(let item):
                FavoriteTagDialog(title: UIStrings.text("修改收藏标签", "Edit favorite tag"), label: UIStrings.text("请输入新的标签（最多20字符）：", "Enter a new tag (up to 20 characters):"), initial: item.tags.joined(separator: " / ")) { tag in
                    state.renameFavorite(item, to: tag)
                }
            }
        }
    }

    private func chip(_ item: ClipboardItem) -> some View {
        let selected = state.selectedFavoriteID == item.id
        let label = item.tags.isEmpty ? emptyTagLabel(for: item) : item.tags.joined(separator: " / ")
        return Text(label)
            .font(.system(size: 13))
            .lineLimit(1)
            .foregroundStyle(selected ? Color.white : Theme.textPrimary)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(selected ? Theme.accentSelected : Theme.control, in: RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
            .background(FavoriteClickObserver { clickCount in
                state.selectedFavoriteID = item.id
                state.focusZone = .favorites
                state.showDetail(item)
                if clickCount == 2 { state.copyFavorite(item, paste: false) }
            })
            .contextMenu {
                Button(UIStrings.text("修改标签", "Edit tag")) { state.selectedFavoriteID = item.id; prompt = .rename(item) }
                Button(UIStrings.text("取消收藏", "Remove favorite")) { state.removeFavoriteItem(item) }
            }
    }

    private func emptyTagLabel(for item: ClipboardItem) -> String {
        let summary = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else { return "未命名收藏" }
        let limit = 24
        return "未命名收藏 · " + (summary.count > limit ? String(summary.prefix(limit - 1)) + "…" : summary)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(Self.itemIDType.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: Self.itemIDType.identifier) { data, _ in
                    guard let data, let text = String(data: data, encoding: .utf8), let id = FavoriteTag.itemID(fromPayload: text) else { return }
                    Task { @MainActor in prompt = .add(itemID: id) }
                }
                return true
            }
            if provider.canLoadObject(ofClass: NSString.self) {
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    guard let text = object as? String, text.hasPrefix("item-id:"), let id = FavoriteTag.itemID(fromPayload: text) else { return }
                    Task { @MainActor in prompt = .add(itemID: id) }
                }
                return true
            }
        }
        return false
    }
}

/// Observes native clicks without consuming events used by menus or drag and drop.
private struct FavoriteClickObserver: NSViewRepresentable {
    let onClick: (Int) -> Void

    func makeNSView(context: Context) -> ClickView {
        let view = ClickView()
        view.onClick = onClick
        return view
    }

    func updateNSView(_ view: ClickView, context: Context) { view.onClick = onClick }

    static func dismantleNSView(_ view: ClickView, coordinator: ()) { view.stopMonitoring() }

    final class ClickView: NSView {
        var onClick: ((Int) -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                if let self, let window = self.window, event.window === window,
                   !self.isHiddenOrHasHiddenAncestor,
                   self.visibleRect.contains(self.convert(event.locationInWindow, from: nil)) {
                    self.onClick?(event.clickCount)
                }
                return event
            }
        }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

struct FavoriteTagDialog: View {
    let title: String
    let label: String
    let initial: String
    let commit: (String) -> FavoriteTag.Validation
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(label).foregroundStyle(.white)
            TextField("", text: $text)
                .textFieldStyle(PanelFieldStyle())
                .focused($focused)
                .onSubmit(submit)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(PanelButtonStyle()).padding(.horizontal, 14).padding(.vertical, 6)
                    .keyboardShortcut(.cancelAction)
                Button("确定") { submit() }
                    .buttonStyle(PanelButtonStyle(fill: Theme.accent)).padding(.horizontal, 14).padding(.vertical, 6)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 340)
        .background(SideStyle.dialogBackground)
        .preferredColorScheme(.dark)
        .onAppear { text = initial; focused = true }
        .alert("错误", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好") {}
        } message: { Text(errorMessage ?? "") }
    }

    private func submit() {
        if !initial.isEmpty, text.trimmingCharacters(in: .whitespacesAndNewlines) == initial { dismiss(); return }
        let result = commit(text)
        if let message = result.message { errorMessage = message } else { dismiss() }
    }
}
