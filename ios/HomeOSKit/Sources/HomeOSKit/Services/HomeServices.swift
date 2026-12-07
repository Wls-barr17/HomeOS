import Foundation

/// Laundry, waste collection and manual calendar events.
public final class HomeService {
    let store: Store
    let reminders: ReminderService
    let finance: FinanceService
    public let tables: Set<String> = ["laundry_load", "waste_schedule", "calendar_event", "reminder"]

    public init(store: Store, reminders: ReminderService, finance: FinanceService) {
        self.store = store; self.reminders = reminders; self.finance = finance
    }

    public func loads(limit: Int = 100) throws -> [LaundryLoad] { try store.list(LaundryLoad.self, order: "started_at DESC", limit: limit) }
    public func activeLoads() throws -> [LaundryLoad] { try store.list(LaundryLoad.self, "status <> 'DONE'", order: "started_at") }

    @discardableResult
    public func saveLoad(_ l: LaundryLoad) throws -> LaundryLoad {
        try store.tx {
            let saved = try store.save(l)
            if l.status != .DONE, let minutes = l.cycleMinutes, minutes > 0 {
                let cycle = l.cycle.map { " \($0)" } ?? ""
                try reminders.upsertFor(.LAUNDRY, l.id, tr("Lavada lista: \(l.clothingType.label)", "Load ready: \(l.clothingType.label)"),
                                        tr("El ciclo\(cycle) terminó.", "The\(cycle) cycle is done."), l.startedAt + Int64(minutes) * 60_000)
            } else {
                try reminders.removeFor(.LAUNDRY, l.id)
            }
            return saved
        }
    }

    @discardableResult
    public func advanceLoad(_ l: LaundryLoad) throws -> LaundryLoad {
        var x = l
        switch l.status {
        case .WASHING: x.status = .DRYING
        case .DRYING: x.status = .DONE; x.finishedAt = Dates.nowMs()
        case .DONE: break
        }
        return try saveLoad(x)
    }

    public func deleteLoad(_ id: String) throws {
        try store.tx { try store.softDelete("laundry_load", id); try reminders.removeFor(.LAUNDRY, id) }
    }

    // MARK: Waste

    public func wasteSchedules() throws -> [WasteSchedule] { try store.list(WasteSchedule.self, order: "waste_type") }

    @discardableResult
    public func saveWaste(_ w: WasteSchedule) throws -> WasteSchedule {
        try store.tx {
            try require(Recurrence.parse(w.recurrenceRule) != nil, tr("Elige cada cuánto pasa la recolección.", "Choose how often pickup happens."))
            let saved = try store.save(w)
            try syncWasteReminder(saved)
            return saved
        }
    }

    public func deleteWaste(_ id: String) throws {
        try store.tx { try store.softDelete("waste_schedule", id); try reminders.removeFor(.WASTE, id) }
    }

    public func nextCollection(_ w: WasteSchedule) -> LocalDate? {
        guard let rec = Recurrence.parse(w.recurrenceRule), let anchor = LocalDate.parse(w.anchorOn) else { return nil }
        let today = Dates.today()
        return rec.matches(anchor, today) ? today : rec.nextAfter(anchor, today)
    }

    private func syncWasteReminder(_ w: WasteSchedule) throws {
        if !w.active { try reminders.removeFor(.WASTE, w.id); return }
        guard let next = nextCollection(w) else { return }
        let time = LocalTime.parse(w.collectionTime) ?? LocalTime(7, 0)
        let before = Int64(w.remindMinutesBefore) * 60_000
        var at = Dates.toMs(next, time) - before
        if at < Dates.nowMs(), let rec = Recurrence.parse(w.recurrenceRule), let anchor = LocalDate.parse(w.anchorOn) {
            at = Dates.toMs(rec.nextAfter(anchor, next), time) - before
        }
        try reminders.upsertFor(.WASTE, w.id, tr("Sacar residuos: \(w.wasteType.label)", "Take out the trash: \(w.wasteType.label)"),
                                tr("La recolección pasa a las \(time).", "Pickup is at \(time)."), at, rule: w.recurrenceRule)
    }

    // MARK: Events

    public func events() throws -> [CalendarEvent] { try store.list(CalendarEvent.self, order: "starts_at") }

    @discardableResult
    public func saveEvent(_ e: CalendarEvent, remindMinutesBefore: Int?) throws -> CalendarEvent {
        try store.tx {
            let saved = try store.save(e)
            if let m = remindMinutesBefore, e.startsAt - Int64(m) * 60_000 > Dates.nowMs() {
                try reminders.upsertFor(.EVENT, e.id, e.title, e.location ?? e.description, e.startsAt - Int64(m) * 60_000, rule: e.recurrenceRule)
            } else {
                try reminders.removeFor(.EVENT, e.id)
            }
            return saved
        }
    }

    public func deleteEvent(_ id: String) throws {
        try store.tx { try store.softDelete("calendar_event", id); try reminders.removeFor(.EVENT, id) }
    }
}

/// Assets, repairs (A8) and preventive maintenance.
public final class MaintenanceService {
    let store: Store
    let reminders: ReminderService
    let finance: FinanceService
    public let tables: Set<String> = ["asset", "repair", "maintenance_plan", "document"]

    public init(store: Store, reminders: ReminderService, finance: FinanceService) {
        self.store = store; self.reminders = reminders; self.finance = finance
    }

    public func assets() throws -> [Asset] { try store.list(Asset.self, order: "name COLLATE NOCASE") }
    public func repairs() throws -> [Repair] {
        try store.list(Repair.self, order: "CASE status WHEN 'RESOLVED' THEN 1 WHEN 'CANCELLED' THEN 2 ELSE 0 END, reported_on DESC")
    }
    public func plans() throws -> [MaintenancePlan] { try store.list(MaintenancePlan.self, order: "active DESC, next_due_on") }
    public func openRepairs() throws -> [Repair] { try store.list(Repair.self, "status NOT IN ('RESOLVED','CANCELLED')") }
    public func warrantiesExpiring(days: Int = 30) throws -> [Asset] {
        try store.list(Asset.self, "warranty_until IS NOT NULL AND warranty_until BETWEEN ? AND ?",
                       [Dates.today().iso, Dates.today().plusDays(days).iso], order: "warranty_until")
    }

    @discardableResult public func saveAsset(_ a: Asset) throws -> Asset { try store.save(a) }
    public func deleteAsset(_ id: String) throws { try store.softDelete("asset", id) }

    private func maintenanceCategory() throws -> String {
        let cats = try finance.categories(.EXPENSE)
        guard let c = Defaults.MAINTENANCE.firstIn(cats, { $0.name }) ?? cats.first else { throw noExpenseCategories() }
        return c.id
    }

    /// A8: a resolved repair with a cost generates (once) a linked maintenance expense.
    @discardableResult
    public func saveRepair(_ r: Repair, accountId: String?) throws -> Repair {
        try store.tx {
            var resolved = r
            if r.status == .RESOLVED && r.resolvedOn == nil { resolved.resolvedOn = Dates.today().iso }
            let saved = try store.save(resolved)
            if resolved.status == .RESOLVED, let cost = resolved.costMinor, cost > 0, let accountId {
                let existing = try store.list(Txn.self, "source_type = 'REPAIR' AND source_id = ?", [r.id]).first
                var txn: Txn
                if let existing { txn = existing } else {
                    txn = Txn(householdId: try store.hid, type: .EXPENSE, amountMinor: cost, accountId: accountId, categoryId: try maintenanceCategory(),
                              occurredOn: resolved.resolvedOn!, sourceType: "REPAIR", sourceId: r.id)
                }
                txn.amountMinor = cost; txn.description = tr("Reparación: \(r.title)", "Repair: \(r.title)"); txn.merchant = r.provider
                try finance.saveTransaction(txn)
                if existing == nil {
                    try store.logAutomation("repair", r.id, tr("Costo de la reparación “\(r.title)” registrado como gasto", "Cost of repair “\(r.title)” recorded as an expense"))
                }
            }
            if resolved.status == .SCHEDULED, let on = resolved.scheduledOn {
                if let d = LocalDate.parse(on) {
                    try reminders.upsertFor(.REPAIR, r.id, tr("Reparación: \(r.title)", "Repair: \(r.title)"), resolved.provider, Dates.toMs(d, LocalTime(8, 0)))
                }
            } else {
                try reminders.removeFor(.REPAIR, r.id)
            }
            return saved
        }
    }

    public func deleteRepair(_ id: String) throws {
        try store.tx { try store.softDelete("repair", id); try reminders.removeFor(.REPAIR, id) }
    }

    @discardableResult
    public func savePlan(_ p: MaintenancePlan) throws -> MaintenancePlan {
        try store.tx {
            let saved = try store.save(p)
            try syncPlanReminder(saved)
            return saved
        }
    }

    /// Marks preventive maintenance as done: advances the next date, optionally with an expense.
    public func completePlan(_ id: String, costMinor: Int64?, accountId: String?) throws {
        try store.tx {
            guard var p = try store.get(MaintenancePlan.self, id), let rec = Recurrence.parse(p.recurrenceRule) else { return }
            let title = p.title
            let due = LocalDate.parse(p.nextDueOn) ?? Dates.today()
            var next = rec.nextAfter(due, due)
            while next <= Dates.today() { next = rec.nextAfter(due, next) }
            p.nextDueOn = next.iso
            let updated = try store.save(p, activity: tr("Mantenimiento realizado: \(title)", "Maintenance done: \(title)"))
            if let costMinor, costMinor > 0, let accountId {
                try finance.saveTransaction(Txn(householdId: try store.hid, type: .EXPENSE, amountMinor: costMinor, accountId: accountId,
                                                categoryId: try maintenanceCategory(), occurredOn: Dates.today().iso,
                                                description: tr("Mantenimiento: \(title)", "Maintenance: \(title)"), sourceType: "MAINTENANCE", sourceId: p.id))
            }
            try syncPlanReminder(updated)
            try store.logAutomation("maintenance_plan", p.id, tr("Próximo mantenimiento de “\(title)”: \(Dates.show(next))", "Next maintenance for “\(title)”: \(Dates.show(next))"))
        }
    }

    public func deletePlan(_ id: String) throws {
        try store.tx { try store.softDelete("maintenance_plan", id); try reminders.removeFor(.MAINTENANCE, id) }
    }

    private func syncPlanReminder(_ p: MaintenancePlan) throws {
        guard p.active, let due = LocalDate.parse(p.nextDueOn) else { try reminders.removeFor(.MAINTENANCE, p.id); return }
        try reminders.upsertFor(.MAINTENANCE, p.id, tr("Mantenimiento: \(p.title)", "Maintenance: \(p.title)"), tr("Programado para hoy.", "Scheduled for today."),
                                Dates.toMs(due, LocalTime(9, 0)))
    }
}
