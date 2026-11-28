import SwiftUI
import Translation

/// "语言与识别" group: translation + image text extraction (ports `ui/language_tools.py`).
struct CalcLanguageToolsPanel: View {
    @ObservedObject var model: LanguageToolsModel
    @ObservedObject var translator: SessionTranslator

    var body: some View {
        VStack(spacing: 4) {
            CalcSectionHeader(
                title: "语言与识别",
                expanded: model.groupExpanded,
                tooltip: (model.groupExpanded ? "收起" : "展开") + "语言与识别",
                action: { model.setGroupExpanded(!model.groupExpanded) }
            )
            if model.groupExpanded {
                VStack(spacing: 5) {
                    toolSection(title: "翻译", kind: .translation, expanded: model.translationExpanded, state: model.translation, showsDirection: true)
                    toolSection(title: "图片文字提取", kind: .ocr, expanded: model.ocrExpanded, state: model.ocr, showsDirection: false)
                }
                .padding(EdgeInsets(top: 4, leading: 8, bottom: 8, trailing: 0))
            }
        }
        .translationTask(translator.configuration) { session in
            await translator.run(session)
        }
    }

    private func toolSection(
        title: String,
        kind: LanguageToolsModel.Kind,
        expanded: Bool,
        state: ToolSectionState,
        showsDirection: Bool
    ) -> some View {
        VStack(spacing: 5) {
            CalcSectionHeader(
                title: title,
                expanded: expanded,
                tooltip: (expanded ? "收起" : "展开") + title,
                action: { model.setExpanded(kind, !expanded) }
            )
            if expanded {
                VStack(alignment: .leading, spacing: 5) {
                    if showsDirection { directionRow }
                    Text(state.status)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.66))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    CalcCodeEditor(
                        text: state.text,
                        revision: state.text.hashValue,
                        isEditable: false,
                        wraps: true,
                        showsLineNumbers: false
                    )
                    .frame(minHeight: 92, maxHeight: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    HStack {
                        Spacer(minLength: 0)
                        Button("复制结果") { model.copyResult(kind) }
                            .buttonStyle(CalcToolbarButtonStyle())
                            .disabled(!state.canCopy)
                    }
                }
                .padding(EdgeInsets(top: 3, leading: 10, bottom: 8, trailing: 0))
            }
        }
    }

    private var directionRow: some View {
        HStack(spacing: 8) {
            Text(model.directionLabel).font(.system(size: 13)).foregroundStyle(Color.white)
            Spacer(minLength: 0)
            Button("交换") { model.swapDirection() }
                .buttonStyle(CalcToolbarButtonStyle())
        }
    }
}
