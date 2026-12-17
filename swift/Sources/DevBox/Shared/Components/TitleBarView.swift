import AppKit
import SwiftUI

private struct TrafficDot: View {
    let color: Color
    let symbol: String
    var enabled = true
    var help: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(white: 0x2a / 255.0).opacity(hovering && enabled ? 1 : 0))
                .frame(width: 13, height: 13)
                .background(color, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { hovering = $0 }
        .help(help ?? "")
    }
}

/// Thin white groove + round handle, like the Python `ADJUST_STYLE` QSlider.
private struct OpacitySlider: View {
    @Binding var value: Int
    private let range = 20...100

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let fraction = CGFloat(value - range.lowerBound) / CGFloat(range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(50.0 / 255)).frame(height: 4)
                Circle().fill(Theme.ink).frame(width: 10, height: 10)
                    .offset(x: (width - 10) * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let ratio = min(max((drag.location.x - 5) / max(1, width - 10), 0), 1)
                value = range.lowerBound + Int((ratio * CGFloat(range.upperBound - range.lowerBound)).rounded())
            })
        }
        .frame(width: 102, height: 20)
    }
}

struct TitleBarView: View {
    @EnvironmentObject var state: AppState
    @State private var timestamp = Int(Date().timeIntervalSince1970)
    @State private var copied = false

    var body: some View {
        HStack(spacing: 8) {
            TrafficDot(color: Theme.trafficClose, symbol: "×") { WindowController.shared.hide() }
            TrafficDot(color: Theme.trafficMin, symbol: "−") { WindowController.shared.hide() }
            TrafficDot(color: Theme.trafficMax, symbol: "+", enabled: false,
                       help: UIStrings.text("窗口大小和位置已锁定", "Window size and position are fixed")) {}
            Text("Tiny").font(.system(size: 14, weight: .semibold)).padding(.leading, 6)
            if !state.minimalMode {
                SystemStatusView(visible: state.windowVisible).padding(.leading, 8)
            }
            Spacer(minLength: 0)
            if !state.minimalMode {
                Button(state.publicIP) { state.fetchPublicIP() }
                    .buttonStyle(CalcToolbarButtonStyle())
                    .help(UIStrings.text("点击后查询公网 IP", "Click to check public IP"))
                Button(action: copyTimestamp) {
                    HStack(spacing: 6) {
                        Text(String(timestamp)).font(Theme.mono)
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(copied ? Theme.success : Theme.textSecondary).frame(width: 14)
                    }
                }
                .buttonStyle(CalcToolbarButtonStyle())
                .help(UIStrings.text("复制时间戳", "Copy timestamp"))
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .milliseconds(800))
                    if !Task.isCancelled { copied = false }
                }
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(Theme.textSecondary).padding(.leading, 8)
                OpacitySlider(value: $state.windowOpacity)
                Text("\(state.windowOpacity)%").monospacedDigit().frame(width: 38)
            }
            PanelAction(icon: "rectangle.compress.vertical", title: state.minimalMode ? UIStrings.text("常规", "Regular") : UIStrings.text("极简", "Minimalist"),
                        active: state.minimalMode) { state.toggleMinimal() }
            if !state.minimalMode {
                PanelAction(icon: "gearshape", title: UIStrings.text("设置", "Settings")) { state.showSettings = true }
                PanelAction(icon: state.windowPinned ? "pin.fill" : "pin", title: UIStrings.text("窗口置顶", "Keep window on top"),
                            active: state.windowPinned) { state.setPinned(!state.windowPinned) }
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8)
        .frame(height: 30)
        .task(id: state.windowVisible && !state.minimalMode) {
            guard state.windowVisible, !state.minimalMode else { return }
            while !Task.isCancelled {
                timestamp = Int(Date().timeIntervalSince1970)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func copyTimestamp() {
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(String(timestamp), forType: .string)
    }
}
