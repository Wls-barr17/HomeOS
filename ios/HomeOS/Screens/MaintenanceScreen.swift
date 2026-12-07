// PLACEHOLDER: replace this file wholesale with the real screen(s). Keep the type names and init parameters,
// they are referenced by App/Route.swift.
import SwiftUI
import HomeOSKit

struct MaintenanceScreen: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        PlaceholderScreen(title: TopRoute.maintenance.title, subtitle: TopRoute.maintenance.description, icon: TopRoute.maintenance.icon)
    }
}
