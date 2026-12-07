import SwiftUI
import Combine
import HomeOSKit

/// Monthly household report: balance, spending by category, budgets vs. actual and household stats.
/// The text version can be shared (Mail, Messages…) with the share sheet.
struct ReportsScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @StateObject private var data = ReportsData()
    @State private var month: YearMonth = {
        let today = Dates.today()
        return today.day <= 5 ? today.yearMonth.plus(-1) : today.yearMonth
    }()
    @State private var forward = true

    var body: some View {
        ScreenScaffold(tr("Reportes", "Reports")) {
            if let text = data.text {
                ShareLink(item: text,
                          subject: Text(tr("Reporte del hogar · \(Dates.showMonth(month))", "Household report · \(Dates.showMonth(month))")),
                          message: nil) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(tr("Enviar reporte por correo", "Email report"))
                .transition(.scale.combined(with: .opacity))
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ReportsMonthSelector(month: month) { delta in
                        forward = delta > 0
                        Motion.animate { month = month.plus(delta) }
                    }
                    if let r = data.report, r.month == month {
                        reportBody(r)
                            .id(month)
                            .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                                    removal: .opacity))
                    } else {
                        LoadingView()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height) * 1.5 else { return }
                let delta = v.translation.width < 0 ? 1 : -1
                forward = delta > 0
                Motion.animate { month = month.plus(delta) }
            })
        }
        .task(id: month) { data.bind(app.container, month: month) }
        .motion(value: data.text != nil)
        .sensoryFeedback(.selection, trigger: month)
    }

    @ViewBuilder
    private func reportBody(_ r: MonthlyReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeCard(highlight: true) {
                StatValue("Balance", money(r.summary.balanceMinor), large: true)
                HStack(alignment: .top) {
                    StatValue(tr("Ingresos", "Income"), money(r.summary.incomeMinor), color: StatusColors.success)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StatValue(tr("Gastos", "Expenses"), money(r.summary.expenseMinor), color: StatusColors.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 8)
                let diff = r.summary.expenseMinor - r.previous.expenseMinor
                if r.previous.expenseMinor > 0 {
                    Text(diff > 0
                         ? tr("Gastaste \(money(diff)) más que el mes anterior.", "You spent \(money(diff)) more than last month.")
                         : tr("Gastaste \(money(-diff)) menos que el mes anterior.", "You spent \(money(-diff)) less than last month."))
                        .font(.footnote)
                        .foregroundStyle(diff > 0 ? StatusColors.danger : StatusColors.success)
                        .padding(.top, 6)
                }
            }
            .staggeredAppear(0)

            if !r.byCategory.isEmpty {
                SectionTitle(tr("Gastos por categoría", "Spending by category"))
                let maxSpent = max(r.byCategory.map(\.spentMinor).max() ?? 1, 1)
                ForEach(Array(r.byCategory.enumerated()), id: \.offset) { index, c in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(c.category?.name ?? tr("Sin categoría", "Uncategorized"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(money(c.spentMinor))
                                .fontWeight(.semibold)
                                .contentTransition(.numericText())
                        }
                        .font(.subheadline)
                        ProgressBar(Double(c.spentMinor) / Double(maxSpent), color: StatusColors.of(c.category?.color))
                    }
                    .padding(.vertical, 2)
                    .staggeredAppear(index + 1)
                }
            }

            if !r.budgets.isEmpty {
                SectionTitle(tr("Presupuesto frente a real", "Budget vs. actual"))
                ForEach(r.budgets) { b in
                    VStack(spacing: 0) {
                        ListRow(b.category?.name ?? "",
                                subtitle: tr("\(money(b.spentMinor)) de \(money(b.budget.limitMinor))", "\(money(b.spentMinor)) of \(money(b.budget.limitMinor))"),
                                trailing: "\(Int(b.ratio * 100)) %", trailingColor: StatusColors.ratio(b.ratio))
                    }
                }
            }

            SectionTitle(tr("Hogar", "Household"))
            HomeCard {
                VStack(alignment: .leading, spacing: 10) {
                    statRow(tr("Compras cerradas", "Shopping trips"), "\(r.shoppingTrips)",
                            tr("Gastado en compras", "Spent on shopping"), money(r.shoppingSpentMinor))
                    statRow(tr("Tareas completadas", "Tasks completed"), "\(r.tasksCompleted)",
                            tr("Mantenimiento", "Maintenance"), money(r.repairsSpentMinor))
                    statRow(tr("Lavadas", "Laundry loads"), "\(r.laundryLoads)",
                            tr("Comidas preparadas", "Meals cooked"), "\(r.mealsCooked)")
                }
            }
            Text(tr("El día 1 de cada mes recibirás un aviso con el reporte del mes anterior. Usa el botón Compartir para enviarlo por correo.",
                    "On the 1st of each month you'll get a notification with last month's report. Use the Share button to email it."))
                .font(.footnote)
                .foregroundStyle(palette.textMuted)
                .padding(.top, 4)
        }
    }

    private func statRow(_ l1: String, _ v1: String, _ l2: String, _ v2: String) -> some View {
        HStack(alignment: .top) {
            StatValue(l1, v1).frame(maxWidth: .infinity, alignment: .leading)
            StatValue(l2, v2).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// "‹ December 2026 ›" with a rolling title.
private struct ReportsMonthSelector: View {
    let month: YearMonth
    let onChange: (Int) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            IconAction("chevron.left", label: tr("Mes anterior", "Previous month")) { onChange(-1) }
            Text(Dates.showMonth(month))
                .font(.headline)
                .frame(maxWidth: .infinity)
                .contentTransition(.numericText())
                .motion(value: month)
            IconAction("chevron.right", label: tr("Mes siguiente", "Next month")) { onChange(1) }
        }
        .foregroundStyle(palette.text)
    }
}

// MARK: - Data

@MainActor
private final class ReportsData: ObservableObject {
    @Published private(set) var report: MonthlyReport?
    @Published private(set) var text: String?
    private var bag: AnyCancellable?

    func bind(_ c: HomeContainer, month: YearMonth) {
        let tables = c.finance.tables.union(["shopping_list", "task", "laundry_load", "meal_plan_entry", "household"])
        bag = c.store.observe(tables) { () -> (MonthlyReport, String) in
            let r = try c.reports.build(month)
            let name = (try? c.households.household())?.name ?? tr("Mi hogar", "My home")
            return (r, c.reports.toText(r, householdName: name))
        }
        .receive(on: DispatchQueue.main)
        .sink { [weak self] value in
            guard let self else { return }
            let (r, text) = value
            Motion.animate {
                if self.report != r { self.report = r }
                self.text = text
            }
        }
    }
}
