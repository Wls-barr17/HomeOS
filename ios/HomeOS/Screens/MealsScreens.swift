// PLACEHOLDER: replace this file wholesale with the real screen(s). Keep the type names and init parameters,
// they are referenced by App/Route.swift.
import SwiftUI
import HomeOSKit

struct MealsScreen: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        PlaceholderScreen(title: TopRoute.meals.title, subtitle: TopRoute.meals.description, icon: TopRoute.meals.icon)
    }
}

struct RecipeScreen: View {
    @EnvironmentObject var app: AppModel
    let recipeId: String

    var body: some View {
        PlaceholderScreen(title: tr("Receta", "Recipe"), subtitle: nil, icon: "hammer.fill")
    }
}
