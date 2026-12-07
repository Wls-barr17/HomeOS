import SwiftUI

/// Animation tokens. Everything is short (≤ 0.35 s) and collapses to a plain fade when Reduce Motion is on.
enum Motion {
    /// Default spring for layout changes, selection indicators and list inserts.
    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.82)
    /// Bouncier spring for small pops (FAB, check marks).
    static let pop = Animation.spring(response: 0.28, dampingFraction: 0.62)
    /// Quick ease for colors and opacity.
    static let quick = Animation.easeOut(duration: 0.18)
    /// Fill animations (progress bars).
    static let fill = Animation.easeOut(duration: 0.35)

    /// `withAnimation` that becomes a short fade when Reduce Motion is enabled.
    @MainActor static func animate<R>(_ animation: Animation = Motion.spring, _ body: () throws -> R) rethrows -> R {
        try withAnimation(UIAccessibility.isReduceMotionEnabled ? .easeInOut(duration: 0.15) : animation, body)
    }
}

extension AnyTransition {
    /// Springy insert/remove for list rows: slides from the top on insert, fades and shrinks on removal.
    static var listItem: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .top).combined(with: .opacity),
            removal: .scale(scale: 0.92).combined(with: .opacity))
    }
    /// Cards and banners that appear from below.
    static var rise: AnyTransition { .offset(y: 16).combined(with: .opacity) }
}

/// Fades and lifts a view in on first appearance, delayed by its position (staggered dashboards and grids).
struct StaggeredAppear: ViewModifier {
    let index: Int
    var step: Double = 0.045
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .scaleEffect(shown || reduceMotion ? 1 : 0.98)
            .onAppear {
                guard !shown else { return }
                let delay = min(Double(index) * step, 0.3)
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Motion.spring.delay(delay)) { shown = true }
            }
    }
}

/// Scales a button slightly while pressed (cards, chips, tab items).
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration, scale: scale)
    }
    private struct PressableBody: View {
        let configuration: ButtonStyleConfiguration
        let scale: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
                .opacity(configuration.isPressed ? 0.9 : 1)
                .animation(Motion.pop, value: configuration.isPressed)
        }
    }
}

extension View {
    /// Staggered entrance; pass the item's index in its list or grid.
    func staggeredAppear(_ index: Int) -> some View { modifier(StaggeredAppear(index: index)) }

    /// Spring animation tied to `value`, or none when Reduce Motion is on.
    func motion<V: Equatable>(_ animation: Animation = Motion.spring, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    let animation: Animation
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.animation(reduceMotion ? .easeInOut(duration: 0.15) : animation, value: value)
    }
}

/// Lets the interactive swipe-back gesture keep working when screens hide the system navigation bar.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
