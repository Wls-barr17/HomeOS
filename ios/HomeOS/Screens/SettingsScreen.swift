// PLACEHOLDER: replace this file wholesale with the real screen(s). Keep the type names and init parameters,
// they are referenced by App/Route.swift. Until then it offers language, appearance and sign out.
import SwiftUI
import HomeOSKit

struct SettingsScreen: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var appearance: AppearanceStore

    var body: some View {
        PlaceholderScreen(title: TopRoute.settings.title, subtitle: TopRoute.settings.description, icon: TopRoute.settings.icon) {
            SectionTitle(tr("Idioma", "Language"))
            LanguagePicker()
            SectionTitle(tr("Tema", "Theme"))
            FilterChips(options: ThemeMode.allCases.map { ($0, $0.title) }, selection: $appearance.mode)
                .padding(.horizontal, -16)
            FilterChips(options: AccentTheme.allCases.map { ($0, $0.title) }, selection: $appearance.accent)
                .padding(.horizontal, -16)
            SectionTitle(tr("Cuenta", "Account"))
            if let s = app.session {
                ListRow(s.name, subtitle: s.email)
            }
            Button(role: .destructive) { app.signOut() } label: {
                Text(tr("Cerrar sesión", "Sign out")).frame(maxWidth: .infinity).frame(height: 44)
            }
            .buttonStyle(.bordered)
            .tint(StatusColors.danger)
            .accessibilityIdentifier("settings.signOut")
        }
    }
}
