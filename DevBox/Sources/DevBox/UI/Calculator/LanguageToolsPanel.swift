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
        .padding(.leading, 4)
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
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.88))
            if showsDirection { directionRow }
            Text(state.status)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.58))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            CalcCodeEditor(
                text: state.text,
                revision: state.text.hashValue,
                isEditable: false,
                wraps: true,
                showsLineNumbers: false
            )
            .frame(height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            HStack {
                Spacer(minLength: 0)
                Button(UIStrings.text("复制结果", "Copy result")) { model.copyResult(kind) }
                    .buttonStyle(CalcToolbarButtonStyle())
                    .disabled(!state.canCopy)
            }
        }
    }

    private var directionRow: some View {
        HStack(spacing: 8) {
            Text(model.directionLabel).font(.system(size: 13)).foregroundStyle(Color.white)
            Spacer(minLength: 0)
            Button(UIStrings.text("交换", "Swap")) { model.swapDirection() }
                .buttonStyle(CalcToolbarButtonStyle())
        }
    }
}
