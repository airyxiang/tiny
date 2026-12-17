import AppKit
import SwiftUI

/// Calculator / editor panel (ports `ui/calculator.py::CalculatorWidget`).
struct CalculatorPanel: View {
    @EnvironmentObject var state: AppState
    @Binding var pane: ToolPaneMode
    @StateObject private var model = CalculatorModel()
    @State private var imageStore: DatabaseImageTextStore?

    init(pane: Binding<ToolPaneMode> = .constant(.regular)) {
        _pane = pane
    }

    var body: some View {
        LayoutSplit(vertical: false, ratio: Binding(
            get: { 1 - state.settings.editorWidthRatio },
            set: { state.settings.editorWidthRatio = 1 - $0 }
        ), firstMinimum: 500, secondMinimum: 360, onEnd: state.saveLayout, hideFirst: pane == .editor) {
            CalcToolsColumn(model: model)
        } second: {
            CalcEditorColumn(model: model, pane: $pane).panelSurface()
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CalcWindowVisibilityObserver { model.windowVisibilityChanged($0) })
        .onAppear(perform: wire)
        .task(id: state.detailRevision) { await sync() }
    }

    private func wire() {
        model.showToast = { message, duration in state.showToast(message, duration: duration) }
        model.copyConversionToPasteboard = { text in
            state.monitor.performWithoutCapture {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
        let store = DatabaseImageTextStore(database: state.database)
        imageStore = store
        model.languageTools.attach(store: store)
    }

    private func sync() async {
        let detail = state.detailItem ?? state.selectedItem
        let editorOnly = detail == nil || (state.detailItem != nil && state.detailEditorOnly)
        guard let item = detail ?? state.selectedFavorite else {
            model.clearSource()
            return
        }
        if item.contentType == .image {
            let payload = await state.loadImagePayload(for: item)
            guard !Task.isCancelled else { return }
            let decoded = await Task.detached(priority: .userInitiated) { ImageCodec.image(from: payload) }.value
            guard !Task.isCancelled else { return }
            model.applySource(content: payload, type: .image, itemID: item.id, hash: item.contentHash,
                              editorOnly: editorOnly, decode: { _ in decoded })
            return
        }
        let content = item.content
        model.applySource(content: content, type: item.contentType, itemID: item.id, hash: item.contentHash, editorOnly: editorOnly)
    }
}

private struct CalcConversionColumn: View {
    @ObservedObject var model: CalculatorModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 5) {
                ForEach(CalculatorModel.groups, id: \.section.id) { group in
                    CalcConversionSectionView(
                        section: group.section,
                        rows: group.rows,
                        outputs: model.outputs,
                        expanded: model.expandedSections.contains(group.section),
                        onToggle: {
                            model.setSection(group.section, expanded: !model.expandedSections.contains(group.section))
                        },
                        onCopy: { label, value in model.copyConversion(label: label, value: value) }
                    )
                }
            }
            .padding(.trailing, 3)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

private struct CalcToolsColumn: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var model: CalculatorModel

    var body: some View {
        LayoutSplit(vertical: false, ratio: Binding(
            get: { 1 - state.settings.languageToolsWidthRatio },
            set: { state.settings.languageToolsWidthRatio = 1 - $0 }
        ), firstMinimum: 196, secondMinimum: 254, onEnd: state.saveLayout) {
            VStack(alignment: .leading, spacing: 5) {
                SectionHeading(title: UIStrings.text("数值与转换", "Conversions"), icon: "number.square.fill", tint: Theme.accent)
                    .frame(height: 26)
                CalcConversionColumn(model: model)
            }
            .padding(8).panelSurface()
        } second: {
            VStack(alignment: .leading, spacing: 6) {
                CalcLanguageToolsPanel(model: model.languageTools, translator: model.translator)
                Divider()
                SectionHeading(title: UIStrings.text("时间戳", "Timestamp"), icon: "clock.fill", tint: .teal)
                VStack(spacing: 3) {
                    CalcConversionField(label: "Unix", value: model.outputs.timestamp, alwaysShowCopy: true) {
                        model.copyConversion(label: "Unix", value: model.outputs.timestamp)
                    }
                    CalcConversionField(label: "UTC", value: model.outputs.utc, alwaysShowCopy: true) {
                        model.copyConversion(label: "UTC", value: model.outputs.utc)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .top)
            .panelSurface()
        }
    }
}

private struct CalcEditorColumn: View {
    @ObservedObject var model: CalculatorModel
    @Binding var pane: ToolPaneMode
    @State private var showImagePreview = false

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                SectionHeading(title: model.mode == .image ? UIStrings.text("图片查看器", "Image") : UIStrings.text("文本编辑器", "Editor"),
                               icon: model.mode == .image ? "photo" : "square.and.pencil", tint: Theme.warning)
                if model.mode == .image {
                    Text("\(Int(model.imagePixelSize.width)) × \(Int(model.imagePixelSize.height))")
                        .font(Theme.mono).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Button { model.toggleLock() } label: {
                    Label(model.lockTitle, systemImage: model.isLocked ? "lock.fill" : "lock.open")
                }
                .buttonStyle(CalcToolbarButtonStyle(checked: model.isLocked, tint: .orange))
                .help(model.lockTooltip)
                PanelAction(icon: pane == .editor ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                            title: pane == .editor ? UIStrings.text("恢复布局", "Restore layout") : UIStrings.text("放大编辑器", "Expand editor")) {
                    pane = pane == .editor ? .regular : .editor
                }
            }
            editorArea.clipShape(RoundedRectangle(cornerRadius: Theme.radiusSM))
            Divider()
            toolbar
        }
        .padding(8)
    }

    private var editorArea: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                if model.mode == .file, let icon = model.fileIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 48, height: 48)
                        .frame(width: 52, height: 52)
                }
                if model.mode == .image, let image = model.image {
                    CalcImagePreview(image: image, displaySize: model.scaledImageSize) { zoomIn in
                        if zoomIn { model.zoomIn() } else { model.zoomOut() }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { showImagePreview = true }
                } else {
                    CalcCodeEditor(
                        text: model.text,
                        revision: model.textRevision,
                        isEditable: !model.isReadOnly,
                        wraps: !model.noWrap,
                        showsLineNumbers: true,
                        onUserEdit: { model.userEdited($0) }
                    )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .onAppear { model.areaSize = proxy.size }
            .onChange(of: proxy.size) { _, size in model.areaSize = size }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showImagePreview) {
            if let image = model.image {
                ImagePreviewDialog(image: image)
            }
        }
    }

    @ViewBuilder private var toolbar: some View {
        if model.mode == .image {
            HStack(spacing: 5) {
                PanelAction(icon: "minus", title: UIStrings.text("缩小", "Zoom out")) { model.zoomOut() }
                Button(UIStrings.text("适应窗口", "Fit")) { model.resetZoom() }
                    .buttonStyle(CalcToolbarButtonStyle()).help(model.zoomResetTooltip)
                Button("100%") { model.actualSize() }
                    .buttonStyle(CalcToolbarButtonStyle(checked: model.imageScale == 1))
                PanelAction(icon: "plus", title: UIStrings.text("放大", "Zoom in")) { model.zoomIn() }
                Spacer(minLength: 0)
                PanelAction(icon: "doc.on.doc", title: UIStrings.text("复制图片", "Copy image"), confirmsCopy: true) { model.copyText() }
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    formatting.fixedSize()
                    Spacer(minLength: 6)
                    outputActions.fixedSize()
                }
                VStack(spacing: 4) {
                    HStack { formatting; Spacer(minLength: 0) }
                    HStack { Spacer(); outputActions }
                }
            }
        }
    }

    private var formatting: some View {
        HStack(spacing: 4) {
            PanelAction(icon: "arrow.turn.down.left", title: UIStrings.text("自动换行", "Word wrap"), active: !model.noWrap) {
                model.noWrap.toggle()
            }
            Divider().frame(height: 15)
            Button(UIStrings.text("JSON 美化", "Format JSON")) { model.prettyJSON() }
            Button(UIStrings.text("JSON 压缩", "Minify JSON")) { model.minifyJSON() }
            Button(UIStrings.text("去空白", "Trim")) { model.trim() }
        }
        .buttonStyle(CalcToolbarButtonStyle())
        .disabled(!model.canEditText)
    }

    private var outputActions: some View {
        HStack(spacing: 5) {
            Button(UIStrings.text("打开方式", "Open in")) { model.openInExternalEditor() }
                .buttonStyle(CalcToolbarButtonStyle())
                .disabled(!model.canOpenExternal)
                .help(UIStrings.text("在 SubEthaEdit 中打开当前文本", "Open current text in SubEthaEdit"))
            PanelAction(icon: "doc.on.doc", title: UIStrings.text("复制", "Copy"), confirmsCopy: true) { model.copyText() }
                .disabled(model.text.isEmpty)
            PanelAction(icon: "trash", title: UIStrings.text("清空编辑区", "Clear editor")) { model.clearText() }
                .disabled(!model.canEditText || model.text.isEmpty)
        }
    }
}

private struct ImagePreviewDialog: View {
    let image: NSImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale = 1.0
    @State private var availableSize = CGSize.zero

    private var fitScale: Double {
        let size = image.size
        guard size.width > 0, size.height > 0, availableSize.width > 0, availableSize.height > 0 else { return 1 }
        return min(8, max(0.05, min(availableSize.width / size.width, availableSize.height / size.height)))
    }

    private var previewSize: CGSize {
        let visible = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        return CGSize(
            width: min(1100, max(760, visible.width * 0.80)),
            height: min(820, max(560, visible.height * 0.80))
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(UIStrings.text("图片预览", "Image preview"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button(UIStrings.text("适应窗口", "Fit to window")) { scale = fitScale }
                    .buttonStyle(CalcToolbarButtonStyle(checked: abs(scale - fitScale) < 0.01))
                Button("100%") { scale = 1 }
                    .buttonStyle(CalcToolbarButtonStyle(checked: abs(scale - 1) < 0.01))
                Button("－") { scale = max(0.05, scale / 1.25) }
                    .buttonStyle(CalcToolbarButtonStyle(width: 26))
                Button("＋") { scale = min(8, scale * 1.25) }
                    .buttonStyle(CalcToolbarButtonStyle(width: 26))
                Button(UIStrings.text("关闭", "Close")) { dismiss() }
                    .buttonStyle(CalcToolbarButtonStyle())
            }
            GeometryReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
                        .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                }
                .background(Theme.inputFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .onAppear {
                    availableSize = proxy.size
                    guard image.size.width > 0, image.size.height > 0 else { return }
                    scale = min(8, max(0.05, min(proxy.size.width / image.size.width, proxy.size.height / image.size.height)))
                }
                .onChange(of: proxy.size) { _, size in
                    availableSize = size
                    if abs(scale - fitScale) < 0.01 { scale = fitScale }
                }
            }
        }
        .padding(12)
        .frame(width: previewSize.width, height: previewSize.height)
        .background(Theme.panelOpaqueBackground)
    }
}

/// Reports when the hosting window is shown / hidden (drives lock release and OCR / translation).
private struct CalcWindowVisibilityObserver: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ObserverView, context: Context) { view.onChange = onChange }

    final class ObserverView: NSView {
        var onChange: (Bool) -> Void = { _ in }
        private var observation: NSKeyValueObservation?
        private var lastValue: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = nil
            guard let window else {
                report(false)
                return
            }
            observation = window.observe(\.isVisible, options: [.initial, .new]) { [weak self] window, _ in
                let visible = window.isVisible
                DispatchQueue.main.async { self?.report(visible) }
            }
        }

        private func report(_ visible: Bool) {
            guard lastValue != visible else { return }
            lastValue = visible
            onChange(visible)
        }
    }
}
