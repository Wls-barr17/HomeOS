import Foundation

// Every synced entity carries id + householdId; bookkeeping columns (created_at, version, deleted_at,
// server_updated_at) are handled by the Store. Field names and enum raw values match Android and Firestore.

/// Enums shown in the UI have a translated `label`.
public protocol Labeled { var label: String { get } }

public struct Household: Equatable, Sendable {
    public var id: String = newId(), name: String, currency: String = "COP", timezone: String = "America/Bogota", ownerUid: String? = nil
    public init(id: String = newId(), name: String, currency: String = "COP", timezone: String = "America/Bogota", ownerUid: String? = nil) {
        self.id = id; self.name = name; self.currency = currency; self.timezone = timezone; self.ownerUid = ownerUid
    }
}

public struct Member: Equatable, Sendable {
    public var householdId: String, userKey: String, displayName: String, role: String = "OWNER"
    public init(householdId: String, userKey: String, displayName: String, role: String = "OWNER") {
        self.householdId = householdId; self.userKey = userKey; self.displayName = displayName; self.role = role
    }
}

// MARK: - Finance

public enum AccountType: String, CaseIterable, Sendable, Labeled {
    case CASH, BANK, CARD, SAVINGS
    public var label: String { switch self { case .CASH: tr("Efectivo", "Cash"); case .BANK: tr("Banco", "Bank"); case .CARD: tr("Tarjeta", "Card"); case .SAVINGS: tr("Ahorro", "Savings") } }
}
public struct Account: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, type: AccountType, openingBalanceMinor: Int64, archived: Bool
    public init(id: String = newId(), householdId: String, name: String, type: AccountType = .CASH, openingBalanceMinor: Int64 = 0, archived: Bool = false) {
        self.id = id; self.householdId = householdId; self.name = name; self.type = type; self.openingBalanceMinor = openingBalanceMinor; self.archived = archived
    }
}

public enum CategoryKind: String, CaseIterable, Sendable, Labeled {
    case EXPENSE, INCOME
    public var label: String { self == .EXPENSE ? tr("Gasto", "Expense") : tr("Ingreso", "Income") }
}
public struct FinanceCategory: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, kind: CategoryKind, color: String?, isDefault: Bool, archived: Bool
    public init(id: String = newId(), householdId: String, name: String, kind: CategoryKind, color: String? = nil, isDefault: Bool = false, archived: Bool = false) {
        self.id = id; self.householdId = householdId; self.name = name; self.kind = kind; self.color = color; self.isDefault = isDefault; self.archived = archived
    }
}

public enum TxnType: String, CaseIterable, Sendable, Labeled {
    case INCOME, EXPENSE, TRANSFER
    public var label: String { switch self { case .INCOME: tr("Ingreso", "Income"); case .EXPENSE: tr("Gasto", "Expense"); case .TRANSFER: tr("Transferencia", "Transfer") } }
}
public struct Txn: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, type: TxnType, amountMinor: Int64, accountId: String, toAccountId: String?, categoryId: String?
    public var occurredOn: String, description: String?, merchant: String?, billId: String?, billDueOn: String?, shoppingListId: String?
    public var sourceType: String?, sourceId: String?, taxDeductible: Bool
    public init(id: String = newId(), householdId: String, type: TxnType, amountMinor: Int64, accountId: String, toAccountId: String? = nil,
                categoryId: String? = nil, occurredOn: String, description: String? = nil, merchant: String? = nil, billId: String? = nil,
                billDueOn: String? = nil, shoppingListId: String? = nil, sourceType: String? = nil, sourceId: String? = nil, taxDeductible: Bool = false) {
        self.id = id; self.householdId = householdId; self.type = type; self.amountMinor = amountMinor; self.accountId = accountId
        self.toAccountId = toAccountId; self.categoryId = categoryId; self.occurredOn = occurredOn; self.description = description
        self.merchant = merchant; self.billId = billId; self.billDueOn = billDueOn; self.shoppingListId = shoppingListId
        self.sourceType = sourceType; self.sourceId = sourceId; self.taxDeductible = taxDeductible
    }
}

public struct Budget: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, month: String, categoryId: String, limitMinor: Int64
    public init(id: String = newId(), householdId: String, month: String, categoryId: String, limitMinor: Int64) {
        self.id = id; self.householdId = householdId; self.month = month; self.categoryId = categoryId; self.limitMinor = limitMinor
    }
}

public struct Bill: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, payee: String?, categoryId: String?, accountId: String?
    public var expectedAmountMinor: Int64?, recurrenceRule: String?, nextDueOn: String, remindDaysBefore: Int, autopay: Bool, active: Bool
    public init(id: String = newId(), householdId: String, name: String, payee: String? = nil, categoryId: String? = nil, accountId: String? = nil,
                expectedAmountMinor: Int64? = nil, recurrenceRule: String? = nil, nextDueOn: String, remindDaysBefore: Int = 2, autopay: Bool = false, active: Bool = true) {
        self.id = id; self.householdId = householdId; self.name = name; self.payee = payee; self.categoryId = categoryId; self.accountId = accountId
        self.expectedAmountMinor = expectedAmountMinor; self.recurrenceRule = recurrenceRule; self.nextDueOn = nextDueOn
        self.remindDaysBefore = remindDaysBefore; self.autopay = autopay; self.active = active
    }
}

public struct SavingsGoal: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, targetMinor: Int64, targetDate: String?, accountId: String?
    public init(id: String = newId(), householdId: String, name: String, targetMinor: Int64, targetDate: String? = nil, accountId: String? = nil) {
        self.id = id; self.householdId = householdId; self.name = name; self.targetMinor = targetMinor; self.targetDate = targetDate; self.accountId = accountId
    }
}

// MARK: - Inventory

public struct Product: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, defaultUnit: String, category: String?, barcode: String?
    public init(id: String = newId(), householdId: String, name: String, defaultUnit: String = "un", category: String? = nil, barcode: String? = nil) {
        self.id = id; self.householdId = householdId; self.name = name; self.defaultUnit = defaultUnit; self.category = category; self.barcode = barcode
    }
}
public struct StorageLocation: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, sortOrder: Int
    public init(id: String = newId(), householdId: String, name: String, sortOrder: Int = 0) {
        self.id = id; self.householdId = householdId; self.name = name; self.sortOrder = sortOrder
    }
}
public struct InventoryItem: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, productId: String, locationId: String?, quantityMilli: Int64, unit: String
    public var minQuantityMilli: Int64?, expiresOn: String?, openedOn: String?
    public init(id: String = newId(), householdId: String, productId: String, locationId: String? = nil, quantityMilli: Int64 = 0, unit: String = "un",
                minQuantityMilli: Int64? = nil, expiresOn: String? = nil, openedOn: String? = nil) {
        self.id = id; self.householdId = householdId; self.productId = productId; self.locationId = locationId; self.quantityMilli = quantityMilli
        self.unit = unit; self.minQuantityMilli = minQuantityMilli; self.expiresOn = expiresOn; self.openedOn = openedOn
    }
}
public enum MovementReason: String, CaseIterable, Sendable, Labeled {
    case PURCHASE, CONSUME, ADJUST, EXPIRED, DISCARD, MEAL
    public var label: String {
        switch self {
        case .PURCHASE: tr("Compra", "Purchase"); case .CONSUME: tr("Consumo", "Used"); case .ADJUST: tr("Ajuste", "Adjustment")
        case .EXPIRED: tr("Vencido", "Expired"); case .DISCARD: tr("Desechado", "Discarded"); case .MEAL: tr("Comida", "Meal")
        }
    }
}
public struct InventoryMovement: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, inventoryItemId: String, deltaMilli: Int64, reason: MovementReason, sourceType: String?, sourceId: String?, occurredAt: Int64
    public init(id: String = newId(), householdId: String, inventoryItemId: String, deltaMilli: Int64, reason: MovementReason, sourceType: String? = nil, sourceId: String? = nil, occurredAt: Int64) {
        self.id = id; self.householdId = householdId; self.inventoryItemId = inventoryItemId; self.deltaMilli = deltaMilli; self.reason = reason
        self.sourceType = sourceType; self.sourceId = sourceId; self.occurredAt = occurredAt
    }
}

// MARK: - Shopping

public enum ListStatus: String, CaseIterable, Sendable { case ACTIVE, COMPLETED, ARCHIVED }
public struct ShoppingList: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, storeName: String?, status: ListStatus, completedAt: Int64?
    public init(id: String = newId(), householdId: String, name: String, storeName: String? = nil, status: ListStatus = .ACTIVE, completedAt: Int64? = nil) {
        self.id = id; self.householdId = householdId; self.name = name; self.storeName = storeName; self.status = status; self.completedAt = completedAt
    }
}
public enum Priority: String, CaseIterable, Sendable, Labeled, Comparable {
    case LOW, NORMAL, HIGH, URGENT
    public var label: String { switch self { case .LOW: tr("Baja", "Low"); case .NORMAL: tr("Normal", "Normal"); case .HIGH: tr("Alta", "High"); case .URGENT: tr("Urgente", "Urgent") } }
    public var rank: Int { Priority.allCases.firstIndex(of: self)! }
    public static func < (a: Priority, b: Priority) -> Bool { a.rank < b.rank }
}
public enum ItemStatus: String, CaseIterable, Sendable, Labeled {
    case PENDING, PURCHASED, SKIPPED
    public var label: String { switch self { case .PENDING: tr("Pendiente", "Pending"); case .PURCHASED: tr("Comprado", "Purchased"); case .SKIPPED: tr("Descartado", "Skipped") } }
}
public enum ItemOrigin: String, CaseIterable, Sendable, Labeled {
    case MANUAL, LOW_STOCK, MEAL_PLAN
    public var label: String { switch self { case .MANUAL: tr("Manual", "Manual"); case .LOW_STOCK: tr("Bajo inventario", "Low stock"); case .MEAL_PLAN: tr("Plan de comidas", "Meal plan") } }
}
public struct ShoppingItem: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, listId: String, productId: String?, name: String, quantityMilli: Int64, unit: String
    public var priority: Priority, estimatedPriceMinor: Int64?, actualPriceMinor: Int64?, status: ItemStatus, origin: ItemOrigin, purchasedAt: Int64?, sortOrder: Int
    public init(id: String = newId(), householdId: String, listId: String, productId: String? = nil, name: String, quantityMilli: Int64 = 1000, unit: String = "un",
                priority: Priority = .NORMAL, estimatedPriceMinor: Int64? = nil, actualPriceMinor: Int64? = nil, status: ItemStatus = .PENDING,
                origin: ItemOrigin = .MANUAL, purchasedAt: Int64? = nil, sortOrder: Int = 0) {
        self.id = id; self.householdId = householdId; self.listId = listId; self.productId = productId; self.name = name; self.quantityMilli = quantityMilli
        self.unit = unit; self.priority = priority; self.estimatedPriceMinor = estimatedPriceMinor; self.actualPriceMinor = actualPriceMinor
        self.status = status; self.origin = origin; self.purchasedAt = purchasedAt; self.sortOrder = sortOrder
    }
}

// MARK: - Tasks and reminders

public enum TaskStatus: String, CaseIterable, Sendable, Labeled {
    case TODO, IN_PROGRESS, DONE, CANCELLED
    public var label: String { switch self { case .TODO: tr("Pendiente", "To do"); case .IN_PROGRESS: tr("En progreso", "In progress"); case .DONE: tr("Hecha", "Done"); case .CANCELLED: tr("Cancelada", "Cancelled") } }
}
public struct HomeTask: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, seriesId: String?, title: String, description: String?, area: String?, priority: Priority
    public var status: TaskStatus, dueOn: String?, dueTime: String?, recurrenceRule: String?, assigneeKey: String?, completedAt: Int64?
    public init(id: String = newId(), householdId: String, seriesId: String? = nil, title: String, description: String? = nil, area: String? = nil,
                priority: Priority = .NORMAL, status: TaskStatus = .TODO, dueOn: String? = nil, dueTime: String? = nil, recurrenceRule: String? = nil,
                assigneeKey: String? = nil, completedAt: Int64? = nil) {
        self.id = id; self.householdId = householdId; self.seriesId = seriesId; self.title = title; self.description = description; self.area = area
        self.priority = priority; self.status = status; self.dueOn = dueOn; self.dueTime = dueTime; self.recurrenceRule = recurrenceRule
        self.assigneeKey = assigneeKey; self.completedAt = completedAt
    }
}

public enum SourceType: String, CaseIterable, Sendable { case BILL, TASK, INVENTORY, WASTE, MAINTENANCE, LAUNDRY, EVENT, REPAIR, MEAL }
public struct Reminder: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, title: String, body: String?, remindAt: Int64, recurrenceRule: String?
    public var sourceType: SourceType?, sourceId: String?, active: Bool
    public init(id: String = newId(), householdId: String, title: String, body: String? = nil, remindAt: Int64, recurrenceRule: String? = nil,
                sourceType: SourceType? = nil, sourceId: String? = nil, active: Bool = true) {
        self.id = id; self.householdId = householdId; self.title = title; self.body = body; self.remindAt = remindAt; self.recurrenceRule = recurrenceRule
        self.sourceType = sourceType; self.sourceId = sourceId; self.active = active
    }
}

// MARK: - Meals

public struct Recipe: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, servings: Int, prepMinutes: Int?, instructions: String?
    public init(id: String = newId(), householdId: String, name: String, servings: Int = 2, prepMinutes: Int? = nil, instructions: String? = nil) {
        self.id = id; self.householdId = householdId; self.name = name; self.servings = servings; self.prepMinutes = prepMinutes; self.instructions = instructions
    }
}
public struct RecipeIngredient: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, recipeId: String, productId: String, quantityMilli: Int64, unit: String, optional: Bool
    public init(id: String = newId(), householdId: String, recipeId: String, productId: String, quantityMilli: Int64, unit: String, optional: Bool = false) {
        self.id = id; self.householdId = householdId; self.recipeId = recipeId; self.productId = productId; self.quantityMilli = quantityMilli; self.unit = unit; self.optional = optional
    }
}
public enum MealSlot: String, CaseIterable, Sendable, Labeled {
    case BREAKFAST, LUNCH, DINNER, SNACK
    public var label: String { switch self { case .BREAKFAST: tr("Desayuno", "Breakfast"); case .LUNCH: tr("Almuerzo", "Lunch"); case .DINNER: tr("Cena", "Dinner"); case .SNACK: tr("Snack", "Snack") } }
}
public enum MealStatus: String, CaseIterable, Sendable, Labeled {
    case PLANNED, COOKED, SKIPPED
    public var label: String { switch self { case .PLANNED: tr("Planeada", "Planned"); case .COOKED: tr("Preparada", "Cooked"); case .SKIPPED: tr("Omitida", "Skipped") } }
}
public struct MealPlanEntry: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, plannedOn: String, slot: MealSlot, recipeId: String?, note: String?, servings: Int?, status: MealStatus
    public init(id: String = newId(), householdId: String, plannedOn: String, slot: MealSlot, recipeId: String? = nil, note: String? = nil, servings: Int? = nil, status: MealStatus = .PLANNED) {
        self.id = id; self.householdId = householdId; self.plannedOn = plannedOn; self.slot = slot; self.recipeId = recipeId; self.note = note; self.servings = servings; self.status = status
    }
}

// MARK: - Calendar, laundry, waste

public struct CalendarEvent: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, title: String, description: String?, location: String?, startsAt: Int64, endsAt: Int64?, allDay: Bool, recurrenceRule: String?
    public init(id: String = newId(), householdId: String, title: String, description: String? = nil, location: String? = nil, startsAt: Int64,
                endsAt: Int64? = nil, allDay: Bool = false, recurrenceRule: String? = nil) {
        self.id = id; self.householdId = householdId; self.title = title; self.description = description; self.location = location
        self.startsAt = startsAt; self.endsAt = endsAt; self.allDay = allDay; self.recurrenceRule = recurrenceRule
    }
}

public enum ClothingType: String, CaseIterable, Sendable, Labeled {
    case WHITES, COLORS, DARKS, DELICATES, TOWELS, BEDDING, MIXED
    public var label: String {
        switch self {
        case .WHITES: tr("Blancos", "Whites"); case .COLORS: tr("Colores", "Colors"); case .DARKS: tr("Oscuros", "Darks"); case .DELICATES: tr("Delicados", "Delicates")
        case .TOWELS: tr("Toallas", "Towels"); case .BEDDING: tr("Ropa de cama", "Bedding"); case .MIXED: tr("Mixta", "Mixed")
        }
    }
}
public enum LaundryStatus: String, CaseIterable, Sendable, Labeled {
    case WASHING, DRYING, DONE
    public var label: String { switch self { case .WASHING: tr("Lavando", "Washing"); case .DRYING: tr("Secando", "Drying"); case .DONE: tr("Lista", "Ready") } }
}
public struct LaundryLoad: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, startedAt: Int64, clothingType: ClothingType, cycle: String?, temperatureC: Int?, cycleMinutes: Int?
    public var status: LaundryStatus, finishedAt: Int64?, costMinor: Int64?, notes: String?
    public init(id: String = newId(), householdId: String, startedAt: Int64, clothingType: ClothingType, cycle: String? = nil, temperatureC: Int? = nil,
                cycleMinutes: Int? = nil, status: LaundryStatus = .WASHING, finishedAt: Int64? = nil, costMinor: Int64? = nil, notes: String? = nil) {
        self.id = id; self.householdId = householdId; self.startedAt = startedAt; self.clothingType = clothingType; self.cycle = cycle
        self.temperatureC = temperatureC; self.cycleMinutes = cycleMinutes; self.status = status; self.finishedAt = finishedAt; self.costMinor = costMinor; self.notes = notes
    }
}

public enum WasteType: String, CaseIterable, Sendable, Labeled {
    case GENERAL, RECYCLABLE, ORGANIC, HAZARDOUS, BULKY
    public var label: String {
        switch self {
        case .GENERAL: tr("Ordinarios", "General waste"); case .RECYCLABLE: tr("Aprovechables", "Recyclables"); case .ORGANIC: tr("Orgánicos", "Organic")
        case .HAZARDOUS: tr("Peligrosos", "Hazardous"); case .BULKY: tr("Voluminosos", "Bulky items")
        }
    }
}
public struct WasteSchedule: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, wasteType: WasteType, recurrenceRule: String, anchorOn: String, collectionTime: String?
    public var remindMinutesBefore: Int, notes: String?, active: Bool
    public init(id: String = newId(), householdId: String, wasteType: WasteType, recurrenceRule: String, anchorOn: String, collectionTime: String? = nil,
                remindMinutesBefore: Int = 60, notes: String? = nil, active: Bool = true) {
        self.id = id; self.householdId = householdId; self.wasteType = wasteType; self.recurrenceRule = recurrenceRule; self.anchorOn = anchorOn
        self.collectionTime = collectionTime; self.remindMinutesBefore = remindMinutesBefore; self.notes = notes; self.active = active
    }
}

// MARK: - Maintenance and documents

public struct Asset: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, name: String, area: String?, brand: String?, model: String?, serialNumber: String?
    public var purchasedOn: String?, warrantyUntil: String?, notes: String?
    public init(id: String = newId(), householdId: String, name: String, area: String? = nil, brand: String? = nil, model: String? = nil,
                serialNumber: String? = nil, purchasedOn: String? = nil, warrantyUntil: String? = nil, notes: String? = nil) {
        self.id = id; self.householdId = householdId; self.name = name; self.area = area; self.brand = brand; self.model = model
        self.serialNumber = serialNumber; self.purchasedOn = purchasedOn; self.warrantyUntil = warrantyUntil; self.notes = notes
    }
}
public enum Severity: String, CaseIterable, Sendable, Labeled {
    case LOW, MEDIUM, HIGH, CRITICAL
    public var label: String { switch self { case .LOW: tr("Baja", "Low"); case .MEDIUM: tr("Media", "Medium"); case .HIGH: tr("Alta", "High"); case .CRITICAL: tr("Crítica", "Critical") } }
}
public enum RepairStatus: String, CaseIterable, Sendable, Labeled {
    case REPORTED, SCHEDULED, IN_PROGRESS, RESOLVED, CANCELLED
    public var label: String {
        switch self {
        case .REPORTED: tr("Reportada", "Reported"); case .SCHEDULED: tr("Programada", "Scheduled"); case .IN_PROGRESS: tr("En curso", "In progress")
        case .RESOLVED: tr("Resuelta", "Resolved"); case .CANCELLED: tr("Cancelada", "Cancelled")
        }
    }
}
public struct Repair: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, assetId: String?, title: String, description: String?, severity: Severity, status: RepairStatus
    public var reportedOn: String, scheduledOn: String?, resolvedOn: String?, provider: String?, costMinor: Int64?
    public init(id: String = newId(), householdId: String, assetId: String? = nil, title: String, description: String? = nil, severity: Severity = .MEDIUM,
                status: RepairStatus = .REPORTED, reportedOn: String, scheduledOn: String? = nil, resolvedOn: String? = nil, provider: String? = nil, costMinor: Int64? = nil) {
        self.id = id; self.householdId = householdId; self.assetId = assetId; self.title = title; self.description = description; self.severity = severity
        self.status = status; self.reportedOn = reportedOn; self.scheduledOn = scheduledOn; self.resolvedOn = resolvedOn; self.provider = provider; self.costMinor = costMinor
    }
}
public struct MaintenancePlan: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, assetId: String?, title: String, recurrenceRule: String, nextDueOn: String, estimatedCostMinor: Int64?, active: Bool
    public init(id: String = newId(), householdId: String, assetId: String? = nil, title: String, recurrenceRule: String, nextDueOn: String,
                estimatedCostMinor: Int64? = nil, active: Bool = true) {
        self.id = id; self.householdId = householdId; self.assetId = assetId; self.title = title; self.recurrenceRule = recurrenceRule
        self.nextDueOn = nextDueOn; self.estimatedCostMinor = estimatedCostMinor; self.active = active
    }
}
public enum DocType: String, CaseIterable, Sendable, Labeled {
    case INVOICE, WARRANTY, CONTRACT, RECEIPT, TAX, OTHER
    public var label: String {
        switch self {
        case .INVOICE: tr("Factura", "Invoice"); case .WARRANTY: tr("Garantía", "Warranty"); case .CONTRACT: tr("Contrato", "Contract")
        case .RECEIPT: tr("Recibo", "Receipt"); case .TAX: tr("Impuestos", "Taxes"); case .OTHER: tr("Otro", "Other")
        }
    }
}
public struct HomeDocument: Identifiable, Equatable, Sendable {
    public var id: String, householdId: String, title: String, type: DocType, fileName: String, mimeType: String, sizeBytes: Int64, localPath: String
    public var issuedOn: String?, expiresOn: String?, linkedType: String?, linkedId: String?
    public init(id: String = newId(), householdId: String, title: String, type: DocType, fileName: String, mimeType: String, sizeBytes: Int64, localPath: String,
                issuedOn: String? = nil, expiresOn: String? = nil, linkedType: String? = nil, linkedId: String? = nil) {
        self.id = id; self.householdId = householdId; self.title = title; self.type = type; self.fileName = fileName; self.mimeType = mimeType
        self.sizeBytes = sizeBytes; self.localPath = localPath; self.issuedOn = issuedOn; self.expiresOn = expiresOn; self.linkedType = linkedType; self.linkedId = linkedId
    }
}

public struct ActivityEntry: Identifiable, Equatable, Sendable {
    public let id: String, entityType: String, action: String, summary: String, actorKey: String?, createdAt: Int64
    public init(id: String, entityType: String, action: String, summary: String, actorKey: String?, createdAt: Int64) {
        self.id = id; self.entityType = entityType; self.action = action; self.summary = summary; self.actorKey = actorKey; self.createdAt = createdAt
    }
}

extension AccountType: SQLRepresentable {}
extension CategoryKind: SQLRepresentable {}
extension TxnType: SQLRepresentable {}
extension MovementReason: SQLRepresentable {}
extension ListStatus: SQLRepresentable {}
extension Priority: SQLRepresentable {}
extension ItemStatus: SQLRepresentable {}
extension ItemOrigin: SQLRepresentable {}
extension TaskStatus: SQLRepresentable {}
extension SourceType: SQLRepresentable {}
extension MealSlot: SQLRepresentable {}
extension MealStatus: SQLRepresentable {}
extension ClothingType: SQLRepresentable {}
extension LaundryStatus: SQLRepresentable {}
extension WasteType: SQLRepresentable {}
extension Severity: SQLRepresentable {}
extension RepairStatus: SQLRepresentable {}
extension DocType: SQLRepresentable {}
