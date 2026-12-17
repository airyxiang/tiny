import AppKit
import SwiftUI

struct SearchField: View {
    @EnvironmentObject var state: AppState
    let placeholder: String
    var focus: FocusState<FocusZone?>.Binding

    var body: some View {
        TextField("", text: $state.search, prompt: Text(placeholder).foregroundColor(Theme.ink.opacity(0.45)))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Theme.ink.opacity(0.90))
            .tint(Theme.accent)
            .padding(.leading, 32).padding(.trailing, 10).padding(.vertical, 8)
            .overlay(alignment: .leading) { Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary).padding(.leading, 10).allowsHitTesting(false) }
            .background(Theme.ink.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.ink.opacity(state.minimalMode ? 0 : 0.18), lineWidth: 1))
            .focused(focus, equals: .search)
            .onKeyPress(phases: [.down, .repeat]) { state.handleSearchKey($0) }
            .onReceive(NotificationCenter.default.publisher(for: .devBoxSearchSelectAll)) { _ in
                // Reapply focus even when the model still says search after editing an AppKit view.
                focus.wrappedValue = nil
                DispatchQueue.main.async {
                    focus.wrappedValue = .search
                    state.focusZone = .search
                    DispatchQueue.main.async {
                        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
                              editor.isFieldEditor else { return }
                        editor.selectAll(nil)
                    }
                }
            }
    }
}
