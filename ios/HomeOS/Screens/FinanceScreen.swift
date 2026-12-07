// PLACEHOLDER: replace this file wholesale with the real screen(s). Keep the type names and init parameters,
// they are referenced by App/Route.swift.
import SwiftUI
import HomeOSKit

struct FinanceScreen: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        PlaceholderScreen(title: TopRoute.finance.title, subtitle: TopRoute.finance.description, icon: TopRoute.finance.icon)
    }
}
