import SwiftUI
import HomeOSKit

/// Weekly meal plan, recipes and the week's ingredient needs (Android's MealsScreen).
struct MealsScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette

    @StateObject private var week = ShoppingLiveQuery<[MealPlanEntry]>([])
    @StateObject private var recipes = ShoppingLiveQuery<[Recipe]>([])
    @StateObject private var needs = ShoppingLiveQuery<[Need]>([])
    @StateObject private var cookable = ShoppingLiveQuery<[Recipe]>([])

    @State private var tab = 0
    @State private var weekStart = Dates.today().monday
    @State private var planFor: MealsPlanTarget?
    @State private var newRecipe = false
    @State private var createdRecipeId: String?
    @State private var cooked = 0

    private var weekEnd: LocalDate { weekStart.plusDays(6) }

    private var fab: Fab? {
        switch tab {
        case 0:
            Fab(tr("Comida", "Meal")) {
                let today = Dates.today()
                planFor = MealsPlanTarget(day: (today < weekStart || today > weekEnd) ? weekStart : today, entry: nil)
            }
        case 1: Fab(tr("Receta", "Recipe")) { newRecipe = true }
        default: nil
        }
    }

    var body: some View {
        ScreenScaffold(tr("Comidas", "Meals"), fab: fab) {
            VStack(spacing: 0) {
                SegmentedTabs(titles: [tr("Semana", "Week"), tr("Recetas", "Recipes"), tr("Ingredientes", "Ingredients")],
                              selection: $tab)
                if tab != 1 {
                    weekSwitcher.transition(.opacity)
                }
                ZStack {
                    switch tab {
                    case 0: weekTab.transition(.opacity)
                    case 1: recipesTab.transition(.opacity)
                    default: ingredientsTab.transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .motion(Motion.quick, value: tab)
        }
        .sensoryFeedback(.success, trigger: cooked)
        .onAppear {
            let c = app.container
            recipes.bind(c.store, c.meals.tables) { try c.meals.recipes() }
            cookable.bind(c.store, c.meals.tables) { try c.meals.cookableNow() }
        }
        .onChange(of: weekStart, initial: true) { _, start in
            let c = app.container
            week.bind(c.store, c.meals.tables, key: start.iso) { try c.meals.week(start) }
            needs.bind(c.store, c.meals.tables, key: start.iso) { try c.meals.needs(start, start.plusDays(6)) }
        }
        .sheet(item: $planFor) { target in
            MealsPlanForm(day: target.day, existing: target.entry, recipes: recipes.value).environmentObject(app)
        }
        .sheet(isPresented: $newRecipe, onDismiss: {
            if let id = createdRecipeId {
                createdRecipeId = nil
                app.go(.recipe(id: id))
            }
        }) {
            MealsRecipeForm(existing: nil) { id in createdRecipeId = id }.environmentObject(app)
        }
    }

    // MARK: Week switcher

    private var weekSwitcher: some View {
        HStack {
            IconAction("chevron.left", label: tr("Semana anterior", "Previous week")) {
                Motion.animate { weekStart = weekStart.plusDays(-7) }
            }
            Text("\(Dates.show(weekStart)) – \(Dates.show(weekEnd))")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .contentTransition(.numericText())
                .motion(value: weekStart)
                .onTapGesture { Motion.animate { weekStart = Dates.today().monday } }
            IconAction("chevron.right", label: tr("Semana siguiente", "Next week")) {
                Motion.animate { weekStart = weekStart.plusDays(7) }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .sensoryFeedback(.selection, trigger: weekStart)
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) else { return }
            Motion.animate { weekStart = weekStart.plusDays(v.translation.width < 0 ? 7 : -7) }
        })
    }

    // MARK: Tabs

    private var weekTab: some View {
        let today = Dates.today()
        let byId = Dictionary(recipes.value.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let days = (0..<7).map { weekStart.plusDays($0) }
        return HomeList {
            ForEach(days, id: \.self) { day in
                let meals = week.value.filter { $0.plannedOn == day.iso }
                SectionTitle(Dates.showShort(day) + (day == today ? tr(" · hoy", " · today") : "")) {
                    IconAction("plus", label: tr("Agregar comida", "Add meal")) {
                        planFor = MealsPlanTarget(day: day, entry: nil)
                    }
                    .foregroundStyle(day == today ? palette.accent : palette.text)
                }
                .foregroundStyle(day == today ? palette.accent : palette.text)
                .homeRow(top: 6, bottom: 0)
                if meals.isEmpty {
                    Text(tr("Sin comidas planeadas", "No meals planned"))
                        .font(.footnote)
                        .foregroundStyle(palette.textMuted)
                        .homeRow(top: 0, bottom: 4)
                }
                ForEach(meals) { entry in
                    mealRow(entry, day: day, recipe: entry.recipeId.flatMap { byId[$0] })
                        .transition(.listItem)
                        .homeRow(top: 3, bottom: 3)
                }
            }
            Color.clear.frame(height: 88).homeRow()
        }
        .refreshable { await pantrySync(app) }
    }

    private func mealRow(_ e: MealPlanEntry, day: LocalDate, recipe: Recipe?) -> some View {
        let dot: Color = switch e.status {
        case .COOKED: StatusColors.success
        case .SKIPPED: StatusColors.muted
        case .PLANNED: StatusColors.info
        }
        let subtitle = pantryJoin([e.slot.label,
                                   e.servings.map { plural($0, tr("porción", "serving"), tr("porciones", "servings")) },
                                   e.status.label])
        return ListRow(recipe?.name ?? (e.note ?? ""), subtitle: subtitle, dot: dot, muted: e.status != .PLANNED,
                       onTap: { planFor = MealsPlanTarget(day: day, entry: e) },
                       accessory: {
                           if e.status == .PLANNED {
                               Button(tr("Preparada", "Mark cooked")) { cook(e) }
                                   .buttonStyle(.borderless)
                                   .font(.subheadline.weight(.semibold))
                                   .foregroundStyle(palette.accent)
                                   .padding(.trailing, 6)
                                   .transition(.scale.combined(with: .opacity))
                           }
                       })
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if e.status == .PLANNED {
                    Button { cook(e) } label: { Label(tr("Preparada", "Mark cooked"), systemImage: "frying.pan") }
                        .tint(StatusColors.success)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) { deleteMeal(e) } label: { Label(tr("Eliminar", "Delete"), systemImage: "trash") }
                    .tint(StatusColors.danger)
                Button { planFor = MealsPlanTarget(day: day, entry: e) } label: { Label(tr("Editar", "Edit"), systemImage: "pencil") }
                    .tint(StatusColors.info)
            }
    }

    private var recipesTab: some View {
        HomeList {
            if !cookable.value.isEmpty {
                HomeCard(highlight: true) {
                    Label {
                        Text(tr("Puedes preparar con lo que tienes", "You can cook with what you have"))
                            .font(.subheadline.weight(.semibold))
                    } icon: {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(StatusColors.success)
                    }
                    Text(cookable.value.map(\.name).joined(separator: ", "))
                        .font(.footnote)
                        .padding(.top, 4)
                }
                .transition(.rise)
                .homeRow(top: 8)
            }
            if recipes.loaded && recipes.value.isEmpty {
                EmptyState("book.closed.fill", title: tr("Sin recetas", "No recipes"),
                           message: tr("Crea recetas con ingredientes para calcular las compras de la semana y descontar el inventario al cocinar.",
                                       "Add recipes with ingredients to plan the week's shopping and deduct inventory when you cook."))
                    .homeRow(top: 8)
            }
            ForEach(Array(recipes.value.enumerated()), id: \.element.id) { index, r in
                ListRow(r.name,
                        subtitle: pantryJoin([plural(r.servings, tr("porción", "serving"), tr("porciones", "servings")),
                                              r.prepMinutes.map { "\($0) min" }]),
                        onTap: { app.go(.recipe(id: r.id)) },
                        leading: {
                            Image(systemName: "fork.knife.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(palette.accent)
                        },
                        accessory: {
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(palette.textMuted)
                                .padding(.trailing, 6)
                        })
                    .staggeredAppear(index)
                    .transition(.listItem)
                    .homeRow()
            }
            Color.clear.frame(height: 88).homeRow()
        }
        .refreshable { await pantrySync(app) }
    }

    private var ingredientsTab: some View {
        let all = needs.value
        let missing = all.filter { $0.missingMilli > 0 }
        let status = missing.isEmpty
            ? tr("todo disponible en el inventario", "all in stock")
            : plural(missing.count, tr("falta", "missing"), tr("faltan", "missing")) + tr(" en el inventario", " from inventory")
        return HomeList {
            HomeCard(highlight: true) {
                Text(tr("Ingredientes de las comidas planeadas", "Ingredients for planned meals"))
                    .font(.subheadline.weight(.semibold))
                Text(plural(all.count, tr("ingrediente", "ingredient"), tr("ingredientes", "ingredients")) + " · " + status)
                    .font(.footnote)
                    .padding(.top, 2)
                    .contentTransition(.numericText())
                if !missing.isEmpty {
                    Button {
                        addMissing()
                    } label: {
                        Label(tr("Agregar faltantes a compras", "Add missing to shopping"), systemImage: "cart.badge.plus")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(palette.accent)
                    .padding(.top, 10)
                    .transition(.rise)
                }
            }
            .motion(value: missing.count)
            .homeRow(top: 8)
            if needs.loaded && all.isEmpty {
                Text(tr("Planea comidas con recetas para ver sus ingredientes.", "Plan meals with recipes to see their ingredients."))
                    .font(.subheadline)
                    .foregroundStyle(palette.textMuted)
                    .homeRow()
            }
            ForEach(all) { n in
                ListRow(n.product.name,
                        subtitle: tr("Necesitas \(Qty.format(n.neededMilli)) \(Qty.unitLabel(n.unit)) · tienes \(Qty.format(n.availableMilli))",
                                     "Need \(Qty.format(n.neededMilli)) \(Qty.unitLabel(n.unit)) · have \(Qty.format(n.availableMilli))"),
                        trailing: n.missingMilli > 0 ? tr("Faltan \(Qty.format(n.missingMilli))", "Missing \(Qty.format(n.missingMilli))") : "OK",
                        trailingColor: n.missingMilli > 0 ? StatusColors.warning : StatusColors.success)
                    .transition(.listItem)
                    .homeRow(top: 3, bottom: 3)
            }
            Color.clear.frame(height: 88).homeRow()
        }
        .refreshable { await pantrySync(app) }
    }

    // MARK: Actions

    private func cook(_ e: MealPlanEntry) {
        let c = app.container
        let model = app
        let hasRecipe = e.recipeId != nil
        cooked += 1
        model.run {
            let n = try c.meals.cook(e.id)
            await model.say(hasRecipe
                            ? tr("Preparada. ", "Cooked. ") + plural(n, tr("ingrediente descontado", "ingredient"), tr("ingredientes descontados", "ingredients"))
                                + tr(" del inventario.", " deducted from inventory.")
                            : tr("Marcada como preparada.", "Marked as cooked."),
                            kind: .success)
        }
    }

    private func deleteMeal(_ e: MealPlanEntry) {
        let c = app.container
        app.run { try c.meals.deleteMeal(e.id) }
    }

    private func addMissing() {
        let c = app.container
        let model = app
        let from = weekStart, to = weekEnd
        model.run {
            let list = try c.shopping.defaultList()
            let n = try c.meals.addMissingToList(list.id, from, to)
            let name = list.name
            await model.say(plural(n, tr("ingrediente agregado", "ingredient added"), tr("ingredientes agregados", "ingredients added"))
                            + tr(" a “\(name)”.", " to “\(name)”."), kind: .success)
        }
    }
}

private struct MealsPlanTarget: Identifiable {
    let id = UUID()
    let day: LocalDate
    let entry: MealPlanEntry?
}

// MARK: - Meal sheet

private struct MealsPlanForm: View {
    @EnvironmentObject var app: AppModel
    let existing: MealPlanEntry?
    let recipes: [Recipe]

    @State private var date: LocalDate
    @State private var slot: MealSlot
    @State private var recipeId: String?
    @State private var note: String
    @State private var servings: String
    @State private var status: MealStatus

    init(day: LocalDate, existing: MealPlanEntry?, recipes: [Recipe]) {
        self.existing = existing
        self.recipes = recipes
        _date = State(initialValue: LocalDate.parse(existing?.plannedOn) ?? day)
        _slot = State(initialValue: existing?.slot ?? .LUNCH)
        _recipeId = State(initialValue: existing?.recipeId)
        _note = State(initialValue: existing?.note ?? "")
        _servings = State(initialValue: existing?.servings.map { String($0) } ?? "")
        _status = State(initialValue: existing?.status ?? .PLANNED)
    }

    private var recipeOptions: [(String?, String)] {
        var options: [(String?, String)] = [(nil, tr("Sin receta (texto libre)", "No recipe (free text)"))]
        options += recipes.map { (Optional($0.id), $0.name) }
        return options
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Planear comida", "Plan meal") : tr("Editar comida", "Edit meal"),
                  onSave: save, onDelete: deleteAction) {
            DateField(tr("Día", "Day"), date: Binding(get: { date }, set: { if let d = $0 { date = d } }), clearable: false)
            Dropdown(tr("Momento", "Meal"), options: MealSlot.allCases.map { ($0, $0.label) }, selection: $slot)
            Dropdown(tr("Receta", "Recipe"), options: recipeOptions, selection: $recipeId)
            TextInput(recipeId == nil ? tr("¿Qué se va a comer?", "What's on the menu?") : tr("Nota (opcional)", "Note (optional)"), text: $note)
            NumberField(tr("Porciones (vacío = las de la receta)", "Servings (blank = recipe default)"), text: $servings)
            if existing != nil {
                Dropdown(tr("Estado", "Status"), options: MealStatus.allCases.map { ($0, $0.label) }, selection: $status)
            }
        }
    }

    private var deleteAction: (() -> Void)? {
        guard let e = existing else { return nil }
        let c = app.container
        let model = app
        return { model.run { try c.meals.deleteMeal(e.id) } }
    }

    private func save() -> String? {
        let text = pantryTrim(note)
        if recipeId == nil && text.isEmpty { return tr("Elige una receta o escribe la comida.", "Pick a recipe or describe the meal.") }
        let c = app.container
        let d = date, s = slot, r = recipeId, st = status
        let portions = Int(servings)
        return app.attempt {
            var e: MealPlanEntry
            if let existing { e = existing } else { e = MealPlanEntry(householdId: try c.store.hid, plannedOn: d.iso, slot: s) }
            e.plannedOn = d.iso
            e.slot = s
            e.recipeId = r
            e.note = text.isEmpty ? nil : text
            e.servings = portions
            e.status = st
            _ = try c.meals.saveMeal(e)
        }
    }
}

// MARK: - Recipe sheet

private struct MealsRecipeForm: View {
    @EnvironmentObject var app: AppModel
    let existing: Recipe?
    var onSaved: ((String) -> Void)?

    @State private var name: String
    @State private var servings: String
    @State private var minutes: String
    @State private var instructions: String

    init(existing: Recipe?, onSaved: ((String) -> Void)? = nil) {
        self.existing = existing
        self.onSaved = onSaved
        _name = State(initialValue: existing?.name ?? "")
        _servings = State(initialValue: String(existing?.servings ?? 2))
        _minutes = State(initialValue: existing?.prepMinutes.map { String($0) } ?? "")
        _instructions = State(initialValue: existing?.instructions ?? "")
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva receta", "New recipe") : tr("Editar receta", "Edit recipe"), onSave: save) {
            TextInput(tr("Nombre", "Name"), text: $name)
            NumberField(tr("Porciones", "Servings"), text: $servings)
            NumberField(tr("Minutos de preparación (opcional)", "Prep time in minutes (optional)"), text: $minutes)
            TextInput(tr("Preparación", "Instructions"), text: $instructions, multiline: true)
        }
    }

    private func save() -> String? {
        let clean = pantryTrim(name)
        if clean.isEmpty { return tr("Escribe el nombre.", "Enter a name.") }
        guard let s = Int(servings), s > 0 else {
            return tr("Las porciones deben ser mayores que cero.", "Servings must be greater than zero.")
        }
        let c = app.container
        let prep = Int(minutes)
        let steps = pantryTrim(instructions).isEmpty ? nil : instructions
        var savedId: String?
        let error = app.attempt {
            var r: Recipe
            if let existing { r = existing } else { r = Recipe(householdId: try c.store.hid, name: clean) }
            r.name = clean
            r.servings = s
            r.prepMinutes = prep
            r.instructions = steps
            savedId = try c.meals.saveRecipe(r).id
        }
        if error == nil, let savedId { onSaved?(savedId) }
        return error
    }
}

// MARK: - Recipe detail

/// A recipe's ingredients and instructions (Android's RecipeScreen).
struct RecipeScreen: View {
    @EnvironmentObject var app: AppModel
    let recipeId: String
    @Environment(\.palette) private var palette

    @StateObject private var detail = ShoppingLiveQuery<RecipeDetail?>(nil)
    @State private var edit = false
    @State private var addIngredient = false
    @State private var confirmDelete = false

    var body: some View {
        ZStack {
            if let d = detail.value {
                content(d)
            } else {
                ScreenScaffold(tr("Receta", "Recipe")) {
                    if !detail.loaded { LoadingView() }
                }
            }
        }
        .onAppear {
            let c = app.container
            let id = recipeId
            detail.bind(c.store, c.meals.tables) { try c.meals.recipe(id) }
        }
        .sheet(isPresented: $edit) {
            if let d = detail.value {
                MealsRecipeForm(existing: d.recipe).environmentObject(app)
            }
        }
        .sheet(isPresented: $addIngredient) {
            MealsIngredientForm(recipeId: recipeId).environmentObject(app)
        }
        .confirmDialog(isPresented: $confirmDelete, title: tr("Eliminar receta", "Delete recipe"),
                       message: tr("Se eliminará “\(detail.value?.recipe.name ?? "")”.", "“\(detail.value?.recipe.name ?? "")” will be deleted."),
                       onConfirm: deleteRecipe)
    }

    @ViewBuilder
    private func content(_ d: RecipeDetail) -> some View {
        let subtitle = plural(d.recipe.servings, tr("porción", "serving"), tr("porciones", "servings"))
            + (d.recipe.prepMinutes.map { " · \($0) min" } ?? "")
        ScreenScaffold(d.recipe.name, subtitle: subtitle,
                       fab: Fab(tr("Ingrediente", "Ingredient")) { addIngredient = true },
                       actions: {
                           IconAction("pencil", label: tr("Editar receta", "Edit recipe")) { edit = true }
                           IconAction("trash", label: tr("Eliminar receta", "Delete recipe")) { confirmDelete = true }
                       }) {
            HomeList {
                SectionTitle(tr("Ingredientes", "Ingredients"))
                    .homeRow(top: 4, bottom: 0)
                if d.ingredients.isEmpty {
                    Text(tr("Agrega los ingredientes con cantidad y unidad.", "Add ingredients with quantity and unit."))
                        .font(.subheadline)
                        .foregroundStyle(palette.textMuted)
                        .homeRow()
                }
                ForEach(d.ingredients) { row in
                    ingredientRow(row)
                        .transition(.listItem)
                        .homeRow(top: 3, bottom: 3)
                }
                if let text = d.recipe.instructions, !text.isEmpty {
                    SectionTitle(tr("Preparación", "Instructions"))
                        .homeRow(top: 8, bottom: 0)
                    HomeCard {
                        Text(text)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .transition(.rise)
                    .homeRow()
                }
                Color.clear.frame(height: 88).homeRow()
            }
        }
    }

    private func ingredientRow(_ row: IngredientRow) -> some View {
        ListRow(row.product.name,
                subtitle: row.ingredient.optional ? tr("Opcional", "Optional") : nil,
                trailing: pantryQty(row.ingredient.quantityMilli, row.ingredient.unit),
                muted: row.ingredient.optional,
                accessory: {
                    Button {
                        removeIngredient(row)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.textMuted)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle(scale: 0.85))
                    .accessibilityLabel(tr("Quitar \(row.product.name)", "Remove \(row.product.name)"))
                })
            .rowSwipeActions(delete: { removeIngredient(row) })
    }

    private func removeIngredient(_ row: IngredientRow) {
        let c = app.container
        let id = row.ingredient.id
        app.run { try c.meals.deleteIngredient(id) }
    }

    private func deleteRecipe() {
        let c = app.container
        let model = app
        let id = recipeId
        model.run(tr("Receta eliminada.", "Recipe deleted."), done: { model.back() }) { try c.meals.deleteRecipe(id) }
    }
}

private struct MealsIngredientForm: View {
    @EnvironmentObject var app: AppModel
    let recipeId: String
    @State private var name = ""
    @State private var qty = "1"
    @State private var unit = Qty.defaultUnit
    @State private var optional = false

    var body: some View {
        FormSheet(tr("Agregar ingrediente", "Add ingredient"), saveLabel: tr("Agregar", "Add"), onSave: save) {
            TextInput(tr("Ingrediente", "Ingredient"), text: $name)
            QtyField(qty: $qty, unit: $unit)
            SwitchRow(tr("Opcional", "Optional"), detail: tr("No se cuenta para compras", "Not counted for shopping"), isOn: $optional)
        }
    }

    private func save() -> String? {
        let clean = pantryTrim(name)
        if clean.isEmpty { return tr("Escribe el ingrediente.", "Enter an ingredient.") }
        guard let q = Qty.parse(qty), q > 0 else { return tr("La cantidad no es válida.", "Invalid quantity.") }
        let c = app.container
        let id = recipeId, u = unit, opt = optional
        return app.attempt { _ = try c.meals.addIngredient(id, clean, q, u, optional: opt) }
    }
}
