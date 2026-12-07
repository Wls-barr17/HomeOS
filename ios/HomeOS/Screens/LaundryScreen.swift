import SwiftUI
import HomeOSKit

/// Laundry loads (Android's LaundryScreen): month summary, loads with their stage (washing → drying → ready)
/// and a one-tap advance; a reminder fires when the cycle ends.
struct LaundryScreen: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.palette) private var palette
    @StateObject private var loads = TasksLiveQuery<[LaundryLoad]>([])
    @State private var editor: LaundryEditorTarget?
    @State private var advanceTick = 0

    var body: some View {
        ScreenScaffold(tr("Lavandería", "Laundry"), fab: Fab(tr("Lavada", "Load")) { editor = .new }) {
            HomeList {
                summary.homeRow(top: 8, bottom: 6)
                if loads.loaded && loads.value.isEmpty {
                    EmptyState("washer.fill", title: tr("Sin lavadas registradas", "No loads logged yet"),
                               message: tr("Registra cada lavada con su tipo de ropa y ciclo. Si indicas la duración, te avisamos cuando termine.",
                                           "Log each load with its clothing type and cycle. Add the duration and we'll let you know when it's done."))
                        .homeRow()
                }
                ForEach(loads.value) { load in
                    LaundryLoadRow(load: load, onTap: { editor = .edit(load) }, onAdvance: { advance(load) })
                        .transition(.listItem)
                        .homeRow()
                        .rowSwipeActions(edit: { editor = .edit(load) }, delete: { delete(load) })
                }
                Color.clear.frame(height: 80).homeRow()
            }
            .refreshable {
                if let sync = app.container.sync { _ = try? await sync.sync() }
            }
        }
        .sensoryFeedback(.success, trigger: advanceTick)
        .sheet(item: $editor) { target in LaundryFormSheet(existing: target.load) }
        .onAppear {
            let store = app.container.store, home = app.container.home
            loads.bind { store.observe(["laundry_load"]) { try home.loads() } }
        }
    }

    private var summary: some View {
        let month = Dates.month()
        let thisMonth = loads.value.filter { Dates.month(Dates.dateOf($0.startedAt)) == month }
        let active = loads.value.filter { $0.status != .DONE }.count
        let spent = thisMonth.reduce(Int64(0)) { $0 + ($1.costMinor ?? 0) }
        return HomeCard(highlight: true) {
            HStack(alignment: .top) {
                StatValue(tr("En curso", "In progress"), "\(active)").frame(maxWidth: .infinity, alignment: .leading)
                StatValue(tr("Este mes", "This month"), "\(thisMonth.count)").frame(maxWidth: .infinity, alignment: .leading)
                StatValue(tr("Gasto del mes", "Spent this month"), money(spent)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func advance(_ load: LaundryLoad) {
        app.run(nil, done: { advanceTick += 1 }) { try app.container.home.advanceLoad(load) }
    }

    private func delete(_ load: LaundryLoad) {
        app.run { try app.container.home.deleteLoad(load.id) }
    }
}

/// Color of each stage (Android: washing = info, drying = warning, ready = success).
private func laundryColor(_ s: LaundryStatus) -> Color {
    switch s {
    case .WASHING: StatusColors.info
    case .DRYING: StatusColors.warning
    case .DONE: StatusColors.success
    }
}

private func laundryIcon(_ s: LaundryStatus) -> String {
    switch s {
    case .WASHING: "washer.fill"
    case .DRYING: "dryer.fill"
    case .DONE: "checkmark.circle.fill"
    }
}

/// One load: title, details, a three-step stage track and the advance button.
private struct LaundryLoadRow: View {
    let load: LaundryLoad
    let onTap: () -> Void
    let onAdvance: () -> Void
    @Environment(\.palette) private var palette

    private var stage: Int { LaundryStatus.allCases.firstIndex(of: load.status) ?? 0 }

    private var subtitle: String {
        var parts = [Dates.showDateTime(load.startedAt)]
        if let t = load.temperatureC { parts.append("\(t) °C") }
        if let m = load.cycleMinutes { parts.append("\(m) min") }
        if let n = load.notes { parts.append(n) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HomeCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Button(action: onTap) {
                    HStack(spacing: 12) {
                        Image(systemName: laundryIcon(load.status))
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(laundryColor(load.status))
                            .frame(width: 36, height: 36)
                            .background(laundryColor(load.status).opacity(0.16), in: Circle())
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.pulse, options: .repeating, isActive: load.status != .DONE)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(load.clothingType.label + (load.cycle.map { " · \($0)" } ?? ""))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            Text(subtitle)
                                .font(.footnote)
                                .foregroundStyle(palette.textMuted)
                                .lineLimit(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(load.status.label)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(laundryColor(load.status))
                            .contentTransition(.numericText())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.98))

                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        ForEach(0..<LaundryStatus.allCases.count, id: \.self) { i in
                            Capsule()
                                .fill(i <= stage ? laundryColor(load.status) : palette.surfaceVariant)
                                .frame(height: 6)
                        }
                    }
                    if let progress = cycleProgress {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            Text(remainingText(at: context.date, progress: progress))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.textMuted)
                                .monospacedDigit()
                        }
                    }
                    if load.status != .DONE {
                        Button(action: onAdvance) {
                            Label(load.status == .WASHING ? tr("A secar", "To dryer") : tr("Lista", "Done"),
                                  systemImage: load.status == .WASHING ? "arrow.right.circle.fill" : "checkmark.circle.fill")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .foregroundStyle(palette.onAccent)
                                .background(palette.accent, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressableStyle(scale: 0.92))
                        .transition(.scale.combined(with: .opacity))
                    }
                }
            }
        }
        .motion(value: load.status)
    }

    /// End time of the wash cycle, while washing with a known duration.
    private var cycleProgress: Int64? {
        guard load.status == .WASHING, let m = load.cycleMinutes, m > 0 else { return nil }
        return load.startedAt + Int64(m) * 60_000
    }

    private func remainingText(at date: Date, progress endMs: Int64) -> String {
        let now = Int64(date.timeIntervalSince1970 * 1000)
        let left = Int((endMs - now) / 60_000)
        return left > 0 ? tr("\(left) min restantes", "\(left) min left") : tr("Ciclo terminado", "Cycle finished")
    }
}

private enum LaundryEditorTarget: Identifiable {
    case new
    case edit(LaundryLoad)
    var id: String {
        switch self { case .new: "new"; case .edit(let l): l.id }
    }
    var load: LaundryLoad? { if case .edit(let l) = self { return l }; return nil }
}

/// Android's LaundryDialog.
private struct LaundryFormSheet: View {
    @EnvironmentObject var app: AppModel
    let existing: LaundryLoad?

    @State private var type: ClothingType
    @State private var cycle: String
    @State private var temp: String
    @State private var minutes: String
    @State private var cost: String
    @State private var notes: String
    @State private var status: LaundryStatus

    init(existing: LaundryLoad?) {
        self.existing = existing
        _type = State(initialValue: existing?.clothingType ?? .MIXED)
        _cycle = State(initialValue: existing?.cycle ?? "")
        _temp = State(initialValue: existing?.temperatureC.map { "\($0)" } ?? "")
        _minutes = State(initialValue: existing == nil ? "60" : (existing?.cycleMinutes.map { "\($0)" } ?? ""))
        _cost = State(initialValue: Money.editable(existing?.costMinor))
        _notes = State(initialValue: existing?.notes ?? "")
        _status = State(initialValue: existing?.status ?? .WASHING)
    }

    var body: some View {
        FormSheet(existing == nil ? tr("Nueva lavada", "New load") : tr("Editar lavada", "Edit load"),
                  onSave: save, onDelete: existing.map { e in { delete(e) } }) {
            Dropdown(tr("Tipo de ropa", "Clothing type"), options: ClothingType.allCases.map { ($0, $0.label) }, selection: $type)
            TextInput(tr("Ciclo (Normal, Delicado, Rápido…)", "Cycle (Normal, Delicate, Quick…)"), text: $cycle)
            NumberField(tr("Temperatura °C (opcional)", "Temperature °C (optional)"), text: $temp)
            NumberField(tr("Duración del ciclo en minutos (aviso al terminar)", "Cycle length in minutes (alert when done)"), text: $minutes)
            MoneyField(tr("Costo (lavandería externa, opcional)", "Cost (laundromat, optional)"), text: $cost)
            TextInput(tr("Notas", "Notes"), text: $notes)
            if existing != nil {
                Dropdown(tr("Estado", "Status"), options: LaundryStatus.allCases.map { ($0, $0.label) }, selection: $status)
            }
        }
    }

    private func save() -> String? {
        let c = moneyOrNil(cost)
        if !cost.trimmingCharacters(in: .whitespaces).isEmpty && c == nil { return tr("El costo no es válido.", "The cost isn't valid.") }
        let cycleText = cycle.trimmingCharacters(in: .whitespacesAndNewlines)
        let notesText = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let error = app.attempt {
            var l: LaundryLoad
            if let existing { l = existing } else { l = LaundryLoad(householdId: try app.container.store.hid, startedAt: Dates.nowMs(), clothingType: type) }
            l.clothingType = type
            l.cycle = cycleText.isEmpty ? nil : cycleText
            l.temperatureC = Int(temp)
            l.cycleMinutes = Int(minutes)
            l.costMinor = c
            l.notes = notesText.isEmpty ? nil : notesText
            l.status = status
            l.finishedAt = status == .DONE ? (existing?.finishedAt ?? Dates.nowMs()) : nil
            try app.container.home.saveLoad(l)
        }
        if error == nil { app.say(tr("Lavada guardada.", "Load saved."), kind: .success) }
        return error
    }

    private func delete(_ l: LaundryLoad) {
        app.run { try app.container.home.deleteLoad(l.id) }
    }
}
