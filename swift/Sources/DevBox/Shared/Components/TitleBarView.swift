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
                Capsule().fill(Color.white.opacity(50.0 / 255)).frame(height: 4)
                Circle().fill(.white).frame(width: 10, height: 10)
                    .offset(x: (width - 10) * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let ratio = min(max((drag.location.x - 5) / max(1, width - 10), 0), 1)
                value = range.lowerBound + Int((ratio * CGFloat(range.upperBound - range.lowerBound)).rounded())
            })
        }
        .frame(width: 200, height: 20)
    }
}

private struct ToggleChip: View {
    let title: String
    var checked = false
    var checkedFill = Color.white.opacity(0.20)
    var checkedForeground = Color.white
    var uncheckedForeground = Color.white
    var hoverFill = Color.white.opacity(0.08)
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .foregroundStyle(checked ? checkedForeground : uncheckedForeground)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(checked ? checkedFill : (hovering ? hoverFill.opacity(2) : hoverFill), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct TitleBarView: View {
    @EnvironmentObject var state: AppState
    @State private var timestamp = Int(Date().timeIntervalSince1970)
    @State private var timestampFlash = false

    var body: some View {
        HStack(spacing: 6) {
            TrafficDot(color: Theme.trafficClose, symbol: "×") { WindowController.shared.hide() }
            TrafficDot(color: Theme.trafficMin, symbol: "−") { WindowController.shared.hide() }
            TrafficDot(color: Theme.trafficMax, symbol: "+", enabled: false, help: "窗口大小和位置已锁定") {}
            Spacer(minLength: 0)

            if !state.minimalMode {
                Text(state.publicIP)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .frame(minWidth: 160, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { state.fetchPublicIP() }
                    .help(UIStrings.text("点击后查询公网 IP", "Click to check public IP"))
                    .pointingHandCursor()

                Text(String(timestamp))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .frame(minWidth: 80, alignment: .leading)
                    .background(Color.white.opacity(timestampFlash ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 3))
                    .contentShape(Rectangle())
                    .onTapGesture(perform: copyTimestamp)
                    .pointingHandCursor()

                OpacitySlider(value: $state.windowOpacity)
                Text("\(state.windowOpacity)%").foregroundStyle(.white).frame(minWidth: 40, alignment: .leading)
            }

            ToggleChip(title: state.minimalMode ? UIStrings.text("常规", "Regular") : UIStrings.text("极简", "Minimalist"), checked: state.minimalMode) { state.toggleMinimal() }

            if !state.minimalMode {
                Button { state.showSettings = true } label: {
                    Text("⚙️").padding(.horizontal, 6).padding(.vertical, 2)
                }
                .buttonStyle(HoverButtonStyle())

                ToggleChip(
                    title: "📌", checked: state.windowPinned,
                    checkedFill: Theme.accent.opacity(0.55), uncheckedForeground: .white.opacity(0.45),
                    hoverFill: Color.white.opacity(0.08)
                ) { state.setPinned(!state.windowPinned) }
                .help(UIStrings.text("置顶显示（始终浮于其它窗口之上）", "Keep window above other windows"))
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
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
        NSPasteboard.general.setString(String(timestamp), forType: .string)
        timestampFlash = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            timestampFlash = false
        }
    }
}

/// Transparent button with a white 10% hover fill (Python `QPushButton:hover`).
struct HoverButtonStyle: ButtonStyle {
    var radius: CGFloat = 6
    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration, radius: radius)
    }
    private struct HoverBody: View {
        let configuration: Configuration
        let radius: CGFloat
        @State private var hovering = false
        var body: some View {
            configuration.label
                .foregroundStyle(Theme.textPrimary)
                .background(Color.white.opacity(configuration.isPressed ? 0.16 : (hovering ? 0.10 : 0)), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .onHover { hovering = $0 }
        }
    }
}

extension View {
    func pointingHandCursor() -> some View {
        onHover { inside in
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}
