import SwiftUI
import Translation

/// "语言与识别" group: translation + image text extraction (ports `ui/language_tools.py`).
struct CalcLanguageToolsPanel: View {
    @ObservedObject var model: LanguageToolsModel
    @ObservedObject var translator: SessionTranslator

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.activeKind == .ocr {
                toolSection(title: UIStrings.text("图片文字提取", "OCR"), kind: .ocr, state: model.ocr, showsDirection: false)
            } else {
                toolSection(title: UIStrings.text("翻译", "Translation"), kind: .translation, state: model.translation, showsDirection: true)
            }
        }
        .translationTask(translator.configuration) { session in
            await translator.run(session)
        }
    }

    private func toolSection(
        title: String,
        kind: LanguageToolsModel.Kind,
        state: ToolSectionState,
        showsDirection: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                SectionHeading(title: title, icon: showsDirection ? "character.bubble.fill" : "text.viewfinder", tint: Theme.palette(.url).tint)
                Spacer(minLength: 0)
                if showsDirection {
                    Text(model.directionLabel).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    PanelAction(icon: "arrow.left.arrow.right", title: UIStrings.text("交换翻译方向", "Swap languages")) {
                        model.swapDirection()
                    }
                }
                PanelAction(icon: "doc.on.doc", title: UIStrings.text("复制结果", "Copy result"), confirmsCopy: true) {
                    model.copyResult(kind)
                }
                .disabled(!state.canCopy)
            }
            .frame(height: 26)
            if !state.canCopy {
                HStack(spacing: 6) {
                    if state.isLoading { ProgressView().controlSize(.small) }
                    Text(state.status == ToolSectionState.idleStatus ? UIStrings.text("等待内容", "Waiting for content") : state.status)
                        .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        .lineLimit(2).help(state.status)
                }
            }
            CalcCodeEditor(text: state.text, revision: state.text.hashValue, isEditable: false,
                           wraps: true, showsLineNumbers: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSM))
        }
    }
}
