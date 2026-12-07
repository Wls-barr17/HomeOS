import SwiftUI
import HomeOSKit

/// Standard list row (Android's ListRow): leading dot or view, title/subtitle, trailing text and optional accessory.
struct ListRow<Leading: View, Accessory: View>: View {
    let title: String
    var subtitle: String?
    var trailing: String?
    var trailingColor: Color?
    var dot: Color?
    var muted: Bool = false
    var onTap: (() -> Void)?
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var accessory: () -> Accessory
    @Environment(\.palette) private var palette

    init(_ title: String, subtitle: String? = nil, trailing: String? = nil, trailingColor: Color? = nil,
         dot: Color? = nil, muted: Bool = false, onTap: (() -> Void)? = nil,
         @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
         @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title; self.subtitle = subtitle; self.trailing = trailing; self.trailingColor = trailingColor
        self.dot = dot; self.muted = muted; self.onTap = onTap; self.leading = leading; self.accessory = accessory
    }

    var body: some View {
        HomeCard(padding: 0) {
            HStack(spacing: 0) {
                if let onTap {
                    Button(action: onTap) { main.contentShape(Rectangle()) }
                        .buttonStyle(PressableStyle(scale: 0.98))
                } else {
                    main
                }
                accessory().padding(.trailing, 8)
            }
        }
    }

    private var main: some View {
        HStack(spacing: 12) {
            leading()
            if let dot { Dot(color: dot) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(muted ? palette.textMuted : palette.text)
                    .lineLimit(2)
                if let subtitle, !subtitle.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing {
                Text(trailing)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(trailingColor ?? palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .motion(value: trailing)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
    }
}

/// Row with an animated check-off: the circle fills with a bounce, the title strikes through and fades,
/// and a success haptic plays. Used for tasks and shopping items.
struct CheckRow<Accessory: View>: View {
    let title: String
    var subtitle: String?
    var trailing: String?
    let checked: Bool
    let onToggle: () -> Void
    var onTap: (() -> Void)?
    @ViewBuilder var accessory: () -> Accessory
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    init(_ title: String, subtitle: String? = nil, trailing: String? = nil, checked: Bool,
         onToggle: @escaping () -> Void, onTap: (() -> Void)? = nil,
         @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title; self.subtitle = subtitle; self.trailing = trailing; self.checked = checked
        self.onToggle = onToggle; self.onTap = onTap; self.accessory = accessory
    }

    var body: some View {
        HomeCard(padding: 0) {
            HStack(spacing: 12) {
                Button {
                    if !reduceMotion {
                        withAnimation(Motion.pop) { pulse = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { withAnimation(Motion.spring) { pulse = false } }
                    }
                    onToggle()
                } label: {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(checked ? StatusColors.success : palette.textMuted)
                        .contentTransition(.symbolEffect(.replace))
                        .scaleEffect(pulse ? 1.25 : 1)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(checked ? tr("Marcar como pendiente", "Mark as pending") : tr("Marcar como hecho", "Mark as done"))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(checked, color: palette.textMuted)
                        .foregroundStyle(checked ? palette.textMuted : palette.text)
                        .lineLimit(2)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.footnote).foregroundStyle(palette.textMuted).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(checked ? 0.75 : 1)
                .contentShape(Rectangle())
                .onTapGesture { onTap?() }
                if let trailing {
                    Text(trailing).font(.subheadline.weight(.bold))
                        .foregroundStyle(checked ? palette.textMuted : palette.text)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                accessory()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .motion(value: checked)
        .sensoryFeedback(trigger: checked) { _, new -> SensoryFeedback? in new ? SensoryFeedback.success : SensoryFeedback.selection }
    }
}

/// A `List` styled as a plain HomeOS column of cards, so rows get native swipe actions and springy
/// insert/remove animations. Put `ListRow`/`CheckRow` inside and add `.homeRow()` to each.
struct HomeList<Content: View>: View {
    @ViewBuilder var content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    var body: some View {
        List { content() }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
    }
}

extension View {
    /// Styles a view as a row of `HomeList` (no separators, clear background, card spacing).
    func homeRow(top: CGFloat = 4, bottom: CGFloat = 4) -> some View {
        self
            .listRowInsets(EdgeInsets(top: top, leading: 16, bottom: bottom, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// Standard trailing swipe actions: delete (destructive, red) and optional edit.
    func rowSwipeActions(edit: (() -> Void)? = nil, delete: (() -> Void)? = nil) -> some View {
        swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if let delete {
                Button(role: .destructive, action: delete) { Label(tr("Eliminar", "Delete"), systemImage: "trash") }
                    .tint(StatusColors.danger)
            }
            if let edit {
                Button(action: edit) { Label(tr("Editar", "Edit"), systemImage: "pencil") }
                    .tint(StatusColors.info)
            }
        }
    }

    /// Leading swipe action (e.g. mark done / purchased).
    func rowLeadingAction(_ title: String, systemImage: String, tint: Color = StatusColors.success, action: @escaping () -> Void) -> some View {
        swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: action) { Label(title, systemImage: systemImage) }.tint(tint)
        }
    }
}
