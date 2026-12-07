// PLACEHOLDER: replace this file wholesale with the real screen(s). Keep the type names and init parameters,
// they are referenced by App/Route.swift.
import SwiftUI
import HomeOSKit

struct ShoppingScreen: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        PlaceholderScreen(title: TopRoute.shopping.title, subtitle: TopRoute.shopping.description, icon: TopRoute.shopping.icon)
    }
}

struct ShoppingListScreen: View {
    @EnvironmentObject var app: AppModel
    let listId: String

    var body: some View {
        PlaceholderScreen(title: tr("Lista de compras", "Shopping list"), subtitle: nil, icon: "hammer.fill")
    }
}
