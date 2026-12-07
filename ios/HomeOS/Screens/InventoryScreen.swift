// PLACEHOLDER: replace this file wholesale with the real screen(s). Keep the type names and init parameters,
// they are referenced by App/Route.swift.
import SwiftUI
import HomeOSKit

struct InventoryScreen: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        PlaceholderScreen(title: TopRoute.inventory.title, subtitle: TopRoute.inventory.description, icon: TopRoute.inventory.icon)
    }
}
