import AppKit
import SwiftUI

/// Calculator / editor panel (ports `ui/calculator.py::CalculatorWidget`).
struct CalculatorPanel: View {
    @EnvironmentObject var state: AppState
    @StateObject private var model = CalculatorModel()
    @State private var imageStore: DatabaseImageTextStore?

    var body: some View {
        LayoutSplit(vertical: false, ratio: Binding(
            get: { 1 - state.settings.editorWidthRatio },
            set: { state.settings.editorWidthRatio = 1 - $0 }
        ), firstMinimum: 520, secondMinimum: 360, onEnd: state.saveLayout) {
            CalcToolsColumn(model: model)
        } second: {
            CalcEditorColumn(model: model)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surface(radius: 14)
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
        guard let item = state.detailItem ?? state.selectedItem ?? state.selectedFavorite else {
            model.clearSource()
            return
        }
        if item.contentType == .image {
            let payload = await state.loadImagePayload(for: item)
            guard !Task.isCancelled else { return }
            let decoded = await Task.detached(priority: .userInitiated) { ImageCodec.image(from: payload) }.value
            guard !Task.isCancelled else { return }
            model.applySource(content: payload, type: .image, itemID: item.id, hash: item.contentHash,
                              decode: { _ in decoded })
            return
        }
        let content = item.content
        model.applySource(content: content, type: item.contentType, itemID: item.id, hash: item.contentHash)
    }
}

private struct CalcConversionColumn: View {
    @ObservedObject var model: CalculatorModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 10) {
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
            .padding(.trailing, 8)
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
        ), firstMinimum: 170, secondMinimum: 336, onEnd: state.saveLayout) {
            CalcConversionColumn(model: model)
        } second: {
            VStack(alignment: .leading, spacing: 10) {
                CalcLanguageToolsPanel(model: model.languageTools, translator: model.translator)
                Spacer(minLength: 0)
                HStack(alignment: .top, spacing: 6) {
                    CalcDateField(title: UIStrings.text("时间戳", "Timestamp"), placeholder: UIStrings.text("UNIX 时间戳", "UNIX Timestamp"), value: model.outputs.timestamp, minWidth: 145)
                    CalcDateField(title: UIStrings.text("UTC 时间", "UTC Time"), placeholder: "YYYY-MM-DD hh:mm:ss", value: model.outputs.utc, minWidth: 185)
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

private struct CalcEditorColumn: View {
    @ObservedObject var model: CalculatorModel
    @State private var showImagePreview = false

    var body: some View {
        VStack(spacing: 5) {
            editorArea
            toolbar
        }
        .padding(12)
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

    private var toolbar: some View {
        HStack(spacing: 4) {
            Spacer(minLength: 0)
            Button(model.lockTitle) { model.toggleLock() }
                .buttonStyle(CalcToolbarButtonStyle(checked: model.isLocked, tint: .orange, minWidth: 60))
                .help(model.lockTooltip)
            Button(UIStrings.text("打开方式", "Open in")) { model.openInExternalEditor() }
                .buttonStyle(CalcToolbarButtonStyle(minWidth: 72))
                .disabled(!model.canOpenExternal)
                .help(UIStrings.text("在 SubEthaEdit 中打开当前文本", "Open current text in SubEthaEdit"))

            Button { model.noWrap.toggle() } label: { Image(systemName: "text.justify").font(.system(size: 13)) }
                .buttonStyle(CalcToolbarButtonStyle(checked: model.noWrap, width: 26))
                .disabled(!model.canEditText)
            Button("{}") { model.prettyJSON() }
                .buttonStyle(CalcToolbarButtonStyle(width: 26))
                .disabled(!model.canEditText)
                .help("JSON 美化（容错）")
            Button("}{") { model.minifyJSON() }
                .buttonStyle(CalcToolbarButtonStyle(width: 26))
                .disabled(!model.canEditText)
                .help("JSON 压缩（最小化）")
            Button("¶") { model.trim() }
                .buttonStyle(CalcToolbarButtonStyle(width: 26))
                .disabled(!model.canEditText)
                .help("去除多余空白")
            if model.mode == .image {
                Button("－") { model.zoomOut() }
                    .buttonStyle(CalcToolbarButtonStyle(width: 26))
                    .help(UIStrings.text("缩小", "Zoom out"))
                Button("⊡") { model.resetZoom() }
                    .buttonStyle(CalcToolbarButtonStyle(width: 26))
                    .help(model.zoomResetTooltip)
                Button("＋") { model.zoomIn() }
                    .buttonStyle(CalcToolbarButtonStyle(width: 26))
                    .help(UIStrings.text("放大", "Zoom in"))
            }
            Button { model.copyText() } label: { Image(systemName: "doc.on.doc").font(.system(size: 13)) }
                .buttonStyle(CalcToolbarButtonStyle(width: 26))
            Button { model.clearText() } label: { Image(systemName: "trash").font(.system(size: 13)) }
                .buttonStyle(CalcToolbarButtonStyle(width: 26))
                .disabled(!model.canEditText)
        }
        .frame(height: 28)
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
                    .foregroundStyle(.white)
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
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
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
        .preferredColorScheme(.dark)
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
