import SwiftUI
import Combine
import HomeOSKit

/// Household history: every change and automation, grouped by day, with who made it.
struct ActivityScreen: View {
    @EnvironmentObject var app: AppModel
    @StateObject private var data = ActivityData()

    var body: some View {
        ScreenScaffold(tr("Historial", "Activity")) {
            HomeList {
                if data.entries.isEmpty {
                    EmptyState("clock.arrow.circlepath", title: tr("Sin actividad", "No activity yet"),
                               message: tr("Aquí verás cada cambio y automatización del hogar.",
                                           "Every change and automation in your household will show up here."))
                        .homeRow()
                }
                ForEach(data.days) { day in
                    SectionTitle(Dates.showShort(day.date)).homeRow(top: 4, bottom: 0)
                    ForEach(day.entries) { e in
                        let parts: [String?] = [String(Dates.timeOf(e.createdAt).description.prefix(5)),
                                                Store.entityLabels[e.entityType],
                                                e.actorKey.flatMap { data.members[$0] }]
                        ListRow(e.summary, subtitle: parts.compactMap { $0 }.joined(separator: " · "), dot: color(e.action))
                            .homeRow()
                            .transition(.listItem)
                    }
                }
            }
            .refreshable {
                guard let sync = app.container.sync else { return }
                _ = try? await sync.sync()
            }
        }
        .task { data.bind(app.container) }
    }

    private func color(_ action: String) -> Color {
        switch action {
        case "AUTOMATION": StatusColors.of("purple")
        case "DELETE": StatusColors.danger
        case "CREATE": StatusColors.success
        default: StatusColors.info
        }
    }
}

private struct ActivityDay: Identifiable, Equatable {
    let date: LocalDate
    let entries: [ActivityEntry]
    var id: String { date.iso }
}

@MainActor
private final class ActivityData: ObservableObject {
    struct Snapshot: Equatable { var entries: [ActivityEntry] = []; var members: [String: String] = [:] }
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var days: [ActivityDay] = []
    private var bag: AnyCancellable?

    var entries: [ActivityEntry] { snapshot.entries }
    var members: [String: String] { snapshot.members }

    func bind(_ c: HomeContainer) {
        guard bag == nil else { return }
        let h = c.households
        bag = c.store.observe(["activity_log", "household", "household_member"]) {
            Snapshot(entries: try h.activity(),
                     members: Dictionary(try h.members().map { ($0.userKey, $0.displayName) }, uniquingKeysWith: { a, _ in a }))
        }
        .receive(on: DispatchQueue.main)
        .sink { [weak self] s in
            guard let self, s != self.snapshot else { return }
            let days = ActivityData.group(s.entries)
            Motion.animate {
                self.snapshot = s
                self.days = days
            }
        }
    }

    /// Groups entries (newest first) by local day, keeping order.
    static func group(_ entries: [ActivityEntry]) -> [ActivityDay] {
        var out: [ActivityDay] = []
        var current: (LocalDate, [ActivityEntry])?
        for e in entries {
            let d = Dates.dateOf(e.createdAt)
            if let c = current, c.0 == d {
                current = (d, c.1 + [e])
            } else {
                if let c = current { out.append(ActivityDay(date: c.0, entries: c.1)) }
                current = (d, [e])
            }
        }
        if let c = current { out.append(ActivityDay(date: c.0, entries: c.1)) }
        return out
    }
}
