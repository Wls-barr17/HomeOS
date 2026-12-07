import SwiftUI
import HomeOSKit

/// Grid of every module, grouped like Android's MoreScreen.
struct MoreScreen: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.palette) private var palette

    private var groups: [(String, [TopRoute])] {
        [
            (tr("Hogar", "Home"), [.inventory, .meals, .laundry, .waste, .maintenance]),
            (tr("Organización", "Organization"), [.calendar, .reminders, .documents]),
            (tr("Análisis", "Insights"), [.reports, .activity]),
            (tr("Cuenta", "Account"), [.settings]),
        ]
    }

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        ScreenScaffold(tr("Módulos", "Modules")) {
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { groupIndex, group in
                        Section {
                            ForEach(Array(group.1.enumerated()), id: \.element) { index, route in
                                ModuleCard(icon: route.icon, title: route.title, description: route.description) {
                                    app.go(route)
                                }
                                .staggeredAppear(groupIndex * 3 + index)
                                .accessibilityIdentifier("more.\(route.rawValue)")
                            }
                        } header: {
                            SectionTitle(group.0)
                        }
                    }
                    Section {
                        ForEach(Array(LegacyModule.allCases.enumerated()), id: \.element) { index, module in
                            ModuleCard(icon: module.icon, title: module.title, description: module.description) {
                                app.go(.legacy(module: module.rawValue))
                            }
                            .staggeredAppear(12 + index)
                        }
                    } header: {
                        SectionTitle(tr("Otros registros", "Other records"))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }
}

private struct ModuleCard: View {
    let icon: String
    let title: String
    let description: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HomeCard(onTap: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(height: 24)
            Spacer().frame(height: 8)
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(description)
                .font(.footnote)
                .foregroundStyle(palette.textMuted)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
        }
    }
}
