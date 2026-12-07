import SwiftUI
import HomeOSKit

/// Temporary body for modules that are not ported yet.
struct PlaceholderScreen<Extra: View>: View {
    let title: String
    var subtitle: String?
    var icon: String
    @ViewBuilder var extra: () -> Extra

    init(title: String, subtitle: String?, icon: String, @ViewBuilder extra: @escaping () -> Extra = { EmptyView() }) {
        self.title = title; self.subtitle = subtitle; self.icon = icon; self.extra = extra
    }

    var body: some View {
        ScreenScaffold(title, subtitle: subtitle) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    EmptyState(icon, title: tr("Próximamente", "Coming soon"),
                               message: tr("Esta sección llegará pronto a iOS.", "This section is coming soon to iOS."))
                        .staggeredAppear(0)
                    extra()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
    }
}
