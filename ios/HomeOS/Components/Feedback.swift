import SwiftUI
import HomeOSKit

// MARK: - Toasts (Android's snackbar messages)

struct Toast: Identifiable, Equatable {
    enum Kind { case info, success, error }
    let id = UUID()
    let text: String
    var kind: Kind = .info
}

/// Queue of transient messages. Each shows for ~2.6 s; tapping dismisses it early.
@MainActor
final class ToastCenter: ObservableObject {
    @Published private(set) var current: Toast?
    private var queue: [Toast] = []
    private var timer: Task<Void, Never>?

    func show(_ text: String, kind: Toast.Kind = .info) {
        guard !text.isEmpty else { return }
        // Avoid stacking the same message twice in a row.
        if current?.text == text || queue.last?.text == text { return }
        queue.append(Toast(text: text, kind: kind))
        if current == nil { next() }
    }

    func dismiss() {
        timer?.cancel()
        Motion.animate { current = nil }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            self?.next()
        }
    }

    private func next() {
        guard !queue.isEmpty else { return }
        let toast = queue.removeFirst()
        Motion.animate { current = toast }
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2600))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }
}

/// Bottom toast host; place it above the tab bar.
struct ToastOverlay: View {
    @ObservedObject var center: ToastCenter
    @Environment(\.palette) private var palette

    var body: some View {
        VStack {
            Spacer()
            if let toast = center.current {
                HStack(spacing: 10) {
                    Image(systemName: icon(toast.kind))
                        .foregroundStyle(color(toast.kind))
                    Text(toast.text)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.dark ? Color(hex: 0x0D1117) : Color(hex: 0xF0F6FC))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(palette.dark ? Color(hex: 0xF0F6FC) : Color(hex: 0x1F2328),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                .padding(.horizontal, 16)
                .id(toast.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { center.dismiss() }
                .gesture(DragGesture(minimumDistance: 10).onEnded { v in if v.translation.height > 0 { center.dismiss() } })
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("toast")
                .sensoryFeedback(toast.kind == .error ? .error : .success, trigger: toast.id)
            }
        }
        .allowsHitTesting(center.current != nil)
    }

    private func icon(_ kind: Toast.Kind) -> String {
        switch kind { case .info: "info.circle.fill"; case .success: "checkmark.circle.fill"; case .error: "exclamationmark.triangle.fill" }
    }
    private func color(_ kind: Toast.Kind) -> Color {
        switch kind { case .info: StatusColors.info; case .success: StatusColors.success; case .error: StatusColors.danger }
    }
}

// MARK: - Confirm dialog

extension View {
    /// Destructive confirmation (Android's ConfirmDialog): `.confirmDialog(item: $deleting, title: …) { item in delete(item) }`.
    func confirmDialog<Item>(item: Binding<Item?>, title: String, message: @escaping (Item) -> String,
                             confirm: String = tr("Eliminar", "Delete"), onConfirm: @escaping (Item) -> Void) -> some View {
        let shown = Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
        return alert(title, isPresented: shown, presenting: item.wrappedValue) { value in
            Button(confirm, role: .destructive) { onConfirm(value) }
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: { value in
            Text(message(value))
        }
    }

    /// Boolean variant.
    func confirmDialog(isPresented: Binding<Bool>, title: String, message: String,
                       confirm: String = tr("Eliminar", "Delete"), onConfirm: @escaping () -> Void) -> some View {
        alert(title, isPresented: isPresented) {
            Button(confirm, role: .destructive, action: onConfirm)
            Button(tr("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

// MARK: - Loading

/// Small inline spinner with optional text.
struct LoadingView: View {
    var text: String?
    @Environment(\.palette) private var palette
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(palette.accent)
            if let text { Text(text).foregroundStyle(palette.textMuted) }
        }
        .frame(maxWidth: .infinity, minHeight: 80)
    }
}
