import AppKit
import SwiftUI

/// Calculator / editor panel (ports `ui/calculator.py::CalculatorWidget`).
struct CalculatorPanel: View {
    @EnvironmentObject var state: AppState
    @StateObject private var model = CalculatorModel()
    @State private var imageStore: DatabaseImageTextStore?

    var body: some View {
        HStack(spacing: 0) {
            CalcConversionColumn(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            CalcEditorColumn(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surface(radius: 14)
        .background(CalcWindowVisibilityObserver { model.windowVisibilityChanged($0) })
        .onAppear(perform: wire)
        .onChange(of: state.detailItem) { _, _ in sync() }
        .onChange(of: state.detailRevision) { _, _ in sync() }
        .onChange(of: state.selectedItemID) { _, _ in sync() }
        .onChange(of: state.selectedFavoriteID) { _, _ in sync() }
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
        sync()
    }

    private func sync() {
        guard let item = state.detailItem ?? state.selectedItem ?? state.selectedFavorite else {
            model.clearSource()
            return
        }
        let content = item.contentType == .image ? state.imagePayload(for: item) : item.content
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
                CalcLanguageToolsPanel(model: model.languageTools, translator: model.translator)
            }
            .padding(.trailing, 6)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

private struct CalcEditorColumn: View {
    @ObservedObject var model: CalculatorModel

    var body: some View {
        VStack(spacing: 5) {
            editorArea
            toolbar
            HStack(alignment: .top, spacing: 10) {
                CalcDateField(title: "Timestamp", placeholder: "UNIX Timestamp", value: model.outputs.timestamp)
                CalcDateField(title: "UTC Time", placeholder: "YYYY-MM-DD hh:mm:ss", value: model.outputs.utc)
            }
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
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            Spacer(minLength: 0)
            Button(model.lockTitle) { model.toggleLock() }
                .buttonStyle(CalcToolbarButtonStyle(checked: model.isLocked, tint: .orange, minWidth: 60))
                .help(model.lockTooltip)
            Button("Open in") { model.openInExternalEditor() }
                .buttonStyle(CalcToolbarButtonStyle(minWidth: 72))
                .disabled(!model.canOpenExternal)
                .help("在 SubEthaEdit 中打开当前文本")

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
                    .help("缩小")
                Button("⊡") { model.resetZoom() }
                    .buttonStyle(CalcToolbarButtonStyle(width: 26))
                    .help(model.zoomResetTooltip)
                Button("＋") { model.zoomIn() }
                    .buttonStyle(CalcToolbarButtonStyle(width: 26))
                    .help("放大")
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
