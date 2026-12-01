import AppKit
import SwiftUI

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
                GeometryReader { geo in
                    let showCalculator = state.settings.calculatorEnabled && !state.minimalMode
                    let middleHeight = showCalculator ? (geo.size.height - 10) * 3 / 5 : geo.size.height
                    VStack(spacing: 10) {
                        middle.frame(height: middleHeight)
                        if showCalculator { calculator.frame(maxHeight: .infinity) }
                    }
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
            GeometryReader { geo in
                let spacing: CGFloat = 12
                let unit = (geo.size.width - spacing) / 10
                HStack(spacing: spacing) {
                    HistoryPanel(focus: $focus).frame(width: unit * 7)
                    RightColumn(focus: $focus).frame(width: unit * 3)
                }
            }
        }
    }

    @ViewBuilder private var calculator: some View {
        CalculatorPanel()
    }
}
