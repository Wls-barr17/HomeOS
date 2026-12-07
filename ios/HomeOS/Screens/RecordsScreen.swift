// PLACEHOLDER: replace this file wholesale with the real screen(s). Keep the type names and init parameters,
// they are referenced by App/Route.swift.
import SwiftUI
import HomeOSKit

struct RecordsScreen: View {
    @EnvironmentObject var app: AppModel
    let module: String

    var body: some View {
        let legacy = LegacyModule(rawValue: module)
        PlaceholderScreen(title: legacy?.title ?? module, subtitle: legacy?.description, icon: legacy?.icon ?? "tray.full.fill")
    }
}
