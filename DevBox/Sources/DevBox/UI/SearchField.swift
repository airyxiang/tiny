import AppKit
import SwiftUI

/// Rounded search field matching Python `SEARCH_STYLE`; forwards navigation keys to `AppState`.
struct SearchField: View {
    @EnvironmentObject var state: AppState
    let placeholder: String
    var focus: FocusState<FocusZone?>.Binding

    var body: some View {
        TextField("", text: $state.search, prompt: Text(placeholder).foregroundColor(.white.opacity(0.45)))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(.white.opacity(0.90))
            .tint(Theme.accent)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 1))
            .padding(6)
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
