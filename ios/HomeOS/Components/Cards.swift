import SwiftUI
import HomeOSKit

/// Rounded surface card (Android's HomeCard). Tappable cards scale slightly while pressed.
struct HomeCard<Content: View>: View {
    var highlight: Bool = false
    var padding: CGFloat = 16
    var onTap: (() -> Void)?
    @ViewBuilder var content: () -> Content
    @Environment(\.palette) private var palette

    init(highlight: Bool = false, padding: CGFloat = 16, onTap: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.highlight = highlight; self.padding = padding; self.onTap = onTap; self.content = content
    }

    var body: some View {
        if let onTap {
            Button(action: onTap) { card }
                .buttonStyle(PressableStyle())
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(highlight ? palette.accentContainer : palette.surface,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.dark ? Color.clear : palette.outline.opacity(0.6), lineWidth: 1))
            .foregroundStyle(palette.text)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Bold section header with an optional trailing action.
struct SectionTitle<Action: View>: View {
    let text: String
    @ViewBuilder var action: () -> Action

    init(_ text: String, @ViewBuilder action: @escaping () -> Action = { EmptyView() }) {
        self.text = text; self.action = action
    }

    var body: some View {
        HStack {
            Text(text).font(.headline.weight(.bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            action()
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
    }
}

/// Label + amount. Long values shrink to stay on one line; changes roll with a numeric transition.
struct StatValue: View {
    let label: String
    let value: String
    var color: Color?
    var large: Bool = false
    @Environment(\.palette) private var palette

    init(_ label: String, _ value: String, color: Color? = nil, large: Bool = false) {
        self.label = label; self.value = value; self.color = color; self.large = large
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(palette.textMuted)
                .lineLimit(1)
            Text(value)
                .font(large ? .system(size: 34, weight: .bold) : .title3.weight(.bold))
                .foregroundStyle(color ?? palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .contentTransition(.numericText())
                .motion(value: value)
        }
        .padding(.trailing, 8)
        .accessibilityElement(children: .combine)
    }
}

/// Small colored capsule label.
struct Pill: View {
    let text: String
    var color: Color?
    @Environment(\.palette) private var palette

    init(_ text: String, color: Color? = nil) { self.text = text; self.color = color }

    var body: some View {
        let c = color ?? palette.accent
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(c)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(c.opacity(0.16), in: Capsule())
    }
}

/// Horizontal bar that fills on appear and when the ratio changes. Color follows `StatusColors.ratio` unless given.
struct ProgressBar: View {
    let ratio: Double
    var color: Color?
    var height: CGFloat = 8
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    init(_ ratio: Double, color: Color? = nil, height: CGFloat = 8) {
        self.ratio = ratio; self.color = color; self.height = height
    }

    private var clamped: Double { ratio.isFinite ? min(max(ratio, 0), 1) : 0 }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.surfaceVariant)
                Capsule()
                    .fill(color ?? StatusColors.ratio(ratio))
                    .frame(width: max(0, geo.size.width * shown))
            }
        }
        .frame(height: height)
        .onAppear { animate(to: clamped, delay: 0.08) }
        .onChange(of: clamped) { _, new in animate(to: new, delay: 0) }
        .accessibilityElement()
        .accessibilityValue(Text("\(Int((ratio * 100).rounded())) %"))
    }

    private func animate(to value: Double, delay: Double) {
        if reduceMotion { shown = value } else { withAnimation(Motion.fill.delay(delay)) { shown = value } }
    }
}

/// Illustrated empty placeholder with a gently bouncing SF Symbol.
struct EmptyState: View {
    let systemImage: String
    let title: String
    let message: String
    @Environment(\.palette) private var palette
    @State private var bounce = 0

    init(_ systemImage: String, title: String, message: String) {
        self.systemImage = systemImage; self.title = title; self.message = message
    }

    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .symbolEffect(.bounce, value: bounce)
                Text(title).font(.headline)
                Text(message).foregroundStyle(palette.textMuted)
            }
            .padding(8)
        }
        .onAppear { bounce += 1 }
        .transition(.rise)
    }
}

/// Small colored dot used in rows and legends.
struct Dot: View {
    let color: Color
    var size: CGFloat = 10
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}
