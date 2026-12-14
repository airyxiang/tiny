import AppKit
import SwiftUI

/// Uses a fixed coordinate space and the ratio at drag start to avoid cumulative drift.
struct LayoutSplit<First: View, Second: View>: View {
    let vertical: Bool
    @Binding var ratio: Double
    let firstMinimum: CGFloat
    let secondMinimum: CGFloat
    let onEnd: () -> Void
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
            let length = min(upper, max(lower, available * (dragRatio ?? ratio)))
            let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                first()
                    .frame(width: vertical ? nil : length, height: vertical ? length : nil)
                    .clipped()
                Rectangle()
                    .fill(Color.white.opacity(hovering ? 0.28 : 0.08))
                    .frame(width: vertical ? nil : 10, height: vertical ? 10 : nil)
                    .contentShape(Rectangle())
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
                    .frame(width: vertical ? nil : available - length, height: vertical ? available - length : nil)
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
            SearchField(placeholder: UIStrings.text("搜索内容或标签...", "Search content or tags..."), focus: focus)
            if state.settings.mfaEnabled { MFASection() }
            if state.settings.favoritesEnabled {
                FavoritesSection()
                    .focusable()
                    .focusEffectDisabled()
                    .focused(focus, equals: .favorites)
                    .onKeyPress(phases: [.down, .repeat]) { state.handleFavoritesKey($0) }
            }
            Spacer(minLength: 0)
        }
    }
}

struct MainView: View {
    @EnvironmentObject var state: AppState
    @FocusState private var focus: FocusZone?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
                .fill(state.windowOpacity >= 100 ? Theme.panelOpaqueBackground : Theme.panelBackground)
            RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).stroke(Theme.panelBorder, lineWidth: 1)
            VStack(spacing: 10) {
                TitleBarView()
                if state.settings.calculatorEnabled && !state.minimalMode {
                    LayoutSplit(vertical: true, ratio: Binding(
                        get: { 1 - state.settings.calculatorHeightRatio },
                        set: { state.settings.calculatorHeightRatio = 1 - $0 }
                    ), firstMinimum: 220, secondMinimum: 260, onEnd: state.saveLayout) {
                        middle
                    } second: {
                        calculator
                    }
                } else {
                    middle
                }
            }
            .padding(10)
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
        .onChange(of: state.focusZone) { _, zone in focus = zone }
        .onChange(of: focus) { _, zone in if let zone { state.focusZone = zone } }
        .onAppear { focus = state.focusZone }
    }

    @ViewBuilder private var middle: some View {
        if state.minimalMode {
            HistoryPanel(focus: $focus)
        } else {
            LayoutSplit(vertical: false, ratio: $state.settings.historyWidthRatio,
                        firstMinimum: 360, secondMinimum: 260, onEnd: state.saveLayout) {
                HistoryPanel(focus: $focus)
            } second: {
                RightColumn(focus: $focus)
            }
        }
    }

    @ViewBuilder private var calculator: some View {
        CalculatorPanel()
    }
}
