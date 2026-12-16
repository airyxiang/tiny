import AppKit
import SwiftUI

/// Uses a fixed coordinate space and the ratio at drag start to avoid cumulative drift.
struct LayoutSplit<First: View, Second: View>: View {
    let vertical: Bool
    @Binding var ratio: Double
    let firstMinimum: CGFloat
    let secondMinimum: CGFloat
    let onEnd: () -> Void
    var hideFirst = false
    var hideSecond = false
    @ViewBuilder let first: () -> First
    @ViewBuilder let second: () -> Second
    @State private var dragRatio: Double?
    @State private var startRatio: Double?
    @State private var hovering = false
    @Namespace private var coordinates

    var body: some View {
        GeometryReader { geometry in
            let extent = vertical ? geometry.size.height : geometry.size.width
            let available = max(0, extent - 10)
            let minimumTotal = firstMinimum + secondMinimum
            let scale = min(1, available / max(1, minimumTotal))
            let lower = firstMinimum * scale
            let upper = max(lower, available - secondMinimum * scale)
            let preferred = min(upper, max(lower, available * (dragRatio ?? ratio)))
            let length = hideSecond ? extent : hideFirst ? 0 : preferred
            let remaining = hideFirst ? extent : hideSecond ? 0 : available - length
            let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                first()
                    .frame(width: vertical ? nil : max(length, lower), height: vertical ? max(length, lower) : nil)
                    .opacity(hideFirst ? 0 : 1)
                    .allowsHitTesting(!hideFirst)
                    .accessibilityHidden(hideFirst)
                    .frame(width: vertical ? nil : length, height: vertical ? length : nil)
                    .clipped()
                Capsule()
                    .fill(hovering ? Theme.accent : Theme.borderStrong)
                    .frame(width: vertical ? 36 : 3, height: vertical ? 3 : 36)
                    .frame(maxWidth: vertical ? .infinity : 10, maxHeight: vertical ? 10 : .infinity)
                    .frame(width: vertical ? nil : 10, height: vertical ? 10 : nil)
                    .frame(width: !vertical && (hideFirst || hideSecond) ? 0 : nil,
                           height: vertical && (hideFirst || hideSecond) ? 0 : nil)
                    .contentShape(Rectangle())
                    .opacity(hideFirst || hideSecond ? 0 : 1)
                    .allowsHitTesting(!hideFirst && !hideSecond)
                    .onHover { inside in
                        hovering = inside
                        if inside { (vertical ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).push() }
                        else { NSCursor.pop() }
                    }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(coordinates))
                        .onChanged { value in
                            if startRatio == nil { startRatio = length / max(1, available) }
                            let delta = vertical ? value.translation.height : value.translation.width
                            dragRatio = min(upper, max(lower, (startRatio ?? ratio) * available + delta)) / max(1, available)
                        }
                        .onEnded { _ in
                            if let dragRatio { ratio = dragRatio }
                            dragRatio = nil
                            startRatio = nil
                            onEnd()
                        })
                second()
                    .frame(width: vertical ? nil : max(remaining, secondMinimum * scale), height: vertical ? max(remaining, secondMinimum * scale) : nil)
                    .opacity(hideSecond ? 0 : 1)
                    .allowsHitTesting(!hideSecond)
                    .accessibilityHidden(hideSecond)
                    .frame(width: vertical ? nil : remaining, height: vertical ? remaining : nil)
                    .clipped()
            }
            .coordinateSpace(name: coordinates)
        }
    }
}

struct RightColumn: View {
    @EnvironmentObject var state: AppState
    var focus: FocusState<FocusZone?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if state.settings.mfaEnabled { MFASection().padding(9).panelSurface(Theme.sidebar) }
            if state.settings.favoritesEnabled {
                FavoritesSection().padding(9).panelSurface(Theme.sidebar)
                    .focusable()
                    .focusEffectDisabled()
                    .focused(focus, equals: .favorites)
                    .onKeyPress(phases: [.down, .repeat]) { state.handleFavoritesKey($0) }
            }
            if !state.settings.favoritesEnabled { Spacer(minLength: 0) }
        }
    }
}

enum ToolPaneMode { case regular, collapsed, editor }

private struct MinimalHeader: View {
    @EnvironmentObject private var state: AppState
    @State private var hovering = false

    var body: some View {
        let title = UIStrings.text("返回常规模式", "Return to Regular Mode")
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
            Button { state.toggleMinimal() } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(hovering ? 0.95 : 0.48))
                    .frame(width: 32, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .onHover { hovering = $0 }
            .help(title)
            .accessibilityLabel(title)
        }
        .frame(height: 20)
        .overlay {
            Capsule().fill(.white.opacity(0.28))
                .frame(width: 36, height: 3)
                .allowsHitTesting(false)
        }
    }
}

struct MainView: View {
    @State private var pane: ToolPaneMode = .regular
    @EnvironmentObject var state: AppState
    @FocusState private var focus: FocusZone?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
                .fill(state.windowOpacity >= 100 ? Theme.panelOpaqueBackground : Theme.panelBackground)
            if !state.minimalMode {
                RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).stroke(Theme.panelBorder, lineWidth: 1)
            }
            VStack(spacing: 0) {
                if state.minimalMode {
                    MinimalHeader()
                    // Keep the native text editor focused for direct typing and IME input.
                    SearchField(placeholder: "", focus: $focus)
                        .padding(.horizontal, 8)
                        .frame(height: state.search.isEmpty ? 0 : nil)
                        .clipped()
                        .allowsHitTesting(!state.search.isEmpty)
                } else {
                    VStack(spacing: 4) {
                        TitleBarView()
                        HStack(spacing: 12) {
                            FilterRow()
                            Spacer(minLength: 0)
                            SearchField(placeholder: UIStrings.text("搜索剪贴板内容或收藏标签…", "Search clipboard or favorite tags…"), focus: $focus)
                                .frame(maxWidth: 420)
                            if state.settings.calculatorEnabled {
                                PanelAction(icon: "rectangle.bottomthird.inset.filled",
                                            title: pane == .collapsed ? UIStrings.text("展开工具区", "Show tools") : UIStrings.text("收起工具区", "Hide tools"),
                                            active: pane != .collapsed) {
                                    pane = pane == .collapsed ? .regular : .collapsed
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4)
                    .background(Theme.toolbar)
                    Divider()
                }
                if state.settings.calculatorEnabled && !state.minimalMode {
                    LayoutSplit(vertical: true, ratio: Binding(
                        get: { 1 - state.settings.calculatorHeightRatio },
                        set: { state.settings.calculatorHeightRatio = 1 - $0 }
                    ), firstMinimum: 220, secondMinimum: 260, onEnd: state.saveLayout, hideFirst: pane == .editor, hideSecond: pane == .collapsed) {
                        middle
                    } second: {
                        calculator
                    }
                } else {
                    middle
                }
            }
            .animation(.easeInOut(duration: 0.18), value: pane)
            .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius))
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .toastOverlay(state.toast)
        .sheet(isPresented: $state.showSettings) { SettingsDialog().environmentObject(state) }
        .sheet(isPresented: Binding(get: { state.comparison != nil }, set: { if !$0 { state.comparison = nil } })) {
            if let pair = state.comparison {
                DiffDialog(left: pair.left.content, right: pair.right.content)
            }
        }
        .onChange(of: state.minimalMode) { _, minimal in
            if minimal && pane == .editor { pane = .regular }
        }
        .onChange(of: pane) { _, mode in
            if mode == .collapsed { state.focusZone = .search; focus = .search }
        }
        .onChange(of: state.focusZone) { _, zone in focus = zone }
        .onChange(of: focus) { _, zone in if let zone { state.focusZone = zone } }
        .onAppear { focus = state.focusZone }
    }

    @ViewBuilder private var middle: some View {
        if state.minimalMode {
            HistoryList(focus: $focus)
        } else {
            LayoutSplit(vertical: false, ratio: $state.settings.historyWidthRatio,
                        firstMinimum: 360, secondMinimum: 260, onEnd: state.saveLayout) {
                HistoryList(focus: $focus).panelSurface(Theme.history)
            } second: {
                RightColumn(focus: $focus)
            }
            .padding(.horizontal, 8).padding(.top, 8)
            .padding(.bottom, pane == .collapsed || !state.settings.calculatorEnabled ? 8 : 0)
        }
    }

    @ViewBuilder private var calculator: some View {
        CalculatorPanel(pane: $pane).padding(.bottom, 8).padding(.top, pane == .editor ? 8 : 0)
    }
}
