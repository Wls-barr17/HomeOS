import SwiftUI
import HomeOSKit

/// Selectable capsule (Android's FilterChip).
struct Chip: View {
    let title: String
    var systemImage: String?
    let selected: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette

    init(_ title: String, systemImage: String? = nil, selected: Bool, action: @escaping () -> Void) {
        self.title = title; self.systemImage = systemImage; self.selected = selected; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected {
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).transition(.scale.combined(with: .opacity))
                } else if let systemImage {
                    Image(systemName: systemImage).font(.caption.weight(.semibold))
                }
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .foregroundStyle(selected ? palette.text : palette.textMuted)
            .background(selected ? palette.accentContainer : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? palette.accent.opacity(0.6) : palette.outline, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .motion(value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Horizontally scrolling single-choice chips: `FilterChips(options: [(.all, "All"), (.open, "Open")], selection: $filter)`.
struct FilterChips<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options.indices, id: \.self) { i in
                    let option = options[i]
                    Chip(option.1, selected: option.0 == selection) {
                        Motion.animate { selection = option.0 }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
    }
}

/// Scrollable text tabs with a sliding underline (matchedGeometryEffect), like Android's Tabs.
struct SegmentedTabs: View {
    let titles: [String]
    @Binding var selection: Int
    @Namespace private var ns
    @Environment(\.palette) private var palette

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                        Button {
                            Motion.animate { selection = index }
                        } label: {
                            VStack(spacing: 6) {
                                Text(title)
                                    .font(.subheadline.weight(index == selection ? .semibold : .medium))
                                    .foregroundStyle(index == selection ? palette.accent : palette.textMuted)
                                    .padding(.horizontal, 12)
                                    .padding(.top, 8)
                                ZStack {
                                    Capsule().fill(Color.clear).frame(height: 3)
                                    if index == selection {
                                        Capsule().fill(palette.accent).frame(height: 3)
                                            .matchedGeometryEffect(id: "underline", in: ns)
                                    }
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(index)
                        .accessibilityAddTraits(index == selection ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
            }
            .overlay(alignment: .bottom) { Rectangle().fill(palette.outline.opacity(0.5)).frame(height: 0.5) }
            .onChange(of: selection) { _, new in Motion.animate { proxy.scrollTo(new, anchor: .center) } }
            .sensoryFeedback(.selection, trigger: selection)
        }
    }
}
