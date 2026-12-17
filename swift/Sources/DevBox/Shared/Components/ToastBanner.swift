import SwiftUI

struct ToastBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 23).padding(.vertical, 18)
            .background(Theme.banner.opacity(0.88), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.borderStrong, lineWidth: 1))
            .allowsHitTesting(false)
    }
}

extension View {
    /// Shows `ToastBanner` bottom-centre while `text` is non-nil (bind to `state.toast`).
    func toastOverlay(_ text: String?) -> some View {
        overlay(alignment: .bottom) {
            if let text {
                ToastBanner(text: text)
                    .padding(.bottom, 56)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: text)
    }
}
