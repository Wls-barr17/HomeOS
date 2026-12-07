import SwiftUI
import HomeOSKit

/// Signed-in shell: one `NavigationStack` per tab and a custom bottom bar with a sliding indicator.
/// Tabs keep their stacks when switching; tapping the active tab pops it to the root.
struct MainShell: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.palette) private var palette
    /// Tabs are built the first time they are opened, then kept alive to preserve their state.
    @State private var visited: Set<HomeTab> = [.dashboard]

    var body: some View {
        // The bar sits below the stacks (not in a safe-area inset): screens end at its top edge, so their
        // bottom-anchored FABs are never hidden behind it.
        VStack(spacing: 0) {
            ZStack {
                ForEach(HomeTab.allCases.filter { visited.contains($0) || app.tab == $0 }) { tab in
                    NavigationStack(path: app.pathBinding(tab)) {
                        TopDestination(route: tab.route)
                            .navigationDestination(for: Route.self) { route in
                                RouteDestination(route: route)
                                    .environment(\.isPushed, true)
                            }
                    }
                    .opacity(app.tab == tab ? 1 : 0)
                    .allowsHitTesting(app.tab == tab)
                    .accessibilityHidden(app.tab != tab)
                }
            }
            TabBar()
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onChange(of: app.tab, initial: true) { _, tab in _ = visited.insert(tab) }
        .background(palette.background.ignoresSafeArea())
    }
}

/// Bottom bar: Home, Finance, Shopping, Tasks, More. The selected pill slides between items
/// (matchedGeometryEffect), the icon bounces and a selection haptic plays.
struct TabBar: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.palette) private var palette
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(HomeTab.allCases) { tab in
                let selected = app.tab == tab
                Button {
                    Motion.animate { app.select(tab) }
                } label: {
                    VStack(spacing: 4) {
                        ZStack {
                            if selected {
                                Capsule()
                                    .fill(palette.accentContainer)
                                    .matchedGeometryEffect(id: "tab.indicator", in: ns)
                            }
                            Image(systemName: tab.route.icon)
                                .font(.system(size: 19, weight: .semibold))
                                .symbolEffect(.bounce, value: selected)
                                .foregroundStyle(selected ? palette.accent : palette.textMuted)
                        }
                        .frame(width: 60, height: 32)
                        Text(tab.route.title)
                            .font(.caption.weight(selected ? .semibold : .medium))
                            .foregroundStyle(selected ? palette.accent : palette.textMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.92))
                .accessibilityLabel(tab.route.title)
                .accessibilityIdentifier("tab.\(tab.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background {
            palette.surface
                .overlay(alignment: .top) { Rectangle().fill(palette.outline.opacity(0.6)).frame(height: 0.5) }
                .ignoresSafeArea(edges: .bottom)
        }
        .sensoryFeedback(.selection, trigger: app.tab)
    }
}
