import SwiftUI
import HomeOSKit

/// Floating action button description for `ScreenScaffold`.
struct Fab {
    var title: String = tr("Añadir", "Add")
    var systemImage: String = "plus"
    var action: () -> Void

    init(_ title: String = tr("Añadir", "Add"), systemImage: String = "plus", action: @escaping () -> Void) {
        self.title = title; self.systemImage = systemImage; self.action = action
    }
}

/// Screen frame shared by every module: bold title (+ optional subtitle), a back button when the screen was
/// pushed, trailing actions and an optional extended FAB that springs in.
///
/// The back button appears automatically for pushed screens (`dismiss`); pass `onBack` to override.
/// The content fills the rest of the screen: use a `ScrollView`, `HomeList` or `VStack` inside.
struct ScreenScaffold<Content: View, Actions: View>: View {
    let title: String
    var subtitle: String?
    var onBack: (() -> Void)?
    var fab: Fab?
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPushed) private var isPushed

    // `actions` comes before `onBack` so that `ScreenScaffold(title) { actions } content: { … }` binds the first
    // trailing closure to the header actions (Swift's forward scan would otherwise give it to `onBack`).
    init(_ title: String, subtitle: String? = nil, fab: Fab? = nil,
         @ViewBuilder actions: @escaping () -> Actions = { EmptyView() },
         onBack: (() -> Void)? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.subtitle = subtitle; self.onBack = onBack; self.fab = fab
        self.actions = actions; self.content = content
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(palette.background.ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) {
            if let fab {
                FabButton(fab: fab)
                    .padding(.trailing, 16)
                    .padding(.bottom, 16)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var backAction: (() -> Void)? {
        if let onBack { return onBack }
        if isPushed { return { dismiss() } }
        return nil
    }

    private var header: some View {
        HStack(spacing: 4) {
            if let back = backAction {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.9))
                .foregroundStyle(palette.text)
                .accessibilityLabel(tr("Volver", "Back"))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                }
            }
            .padding(.leading, backAction == nil ? 12 : 0)
            Spacer(minLength: 8)
            HStack(spacing: 6) { actions() }
                .foregroundStyle(palette.text)
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(minHeight: 52)
    }
}

/// Extended FAB with a spring entrance and a light haptic.
struct FabButton: View {
    let fab: Fab
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            fab.action()
        } label: {
            Label(fab.title, systemImage: fab.systemImage)
                .font(.body.weight(.semibold))
                .padding(.horizontal, 20)
                .frame(height: 54)
                .foregroundStyle(palette.onAccent)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .scaleEffect(shown || reduceMotion ? 1 : 0.4)
        .opacity(shown ? 1 : 0)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Motion.pop.delay(0.08)) { shown = true } }
        .accessibilityIdentifier("fab")
    }
}

/// Small round icon button for `ScreenScaffold` actions.
struct IconAction: View {
    let systemImage: String
    let label: String
    let action: () -> Void
    init(_ systemImage: String, label: String, action: @escaping () -> Void) {
        self.systemImage = systemImage; self.label = label; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.88))
        .accessibilityLabel(label)
    }
}

// MARK: - Pushed-screen flag

private struct IsPushedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True for screens pushed on a tab's navigation stack (they show a back button).
    var isPushed: Bool {
        get { self[IsPushedKey.self] }
        set { self[IsPushedKey.self] = newValue }
    }
}
