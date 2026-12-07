package com.homeos.homeos.domain

import com.homeos.homeos.core.newId
import com.homeos.homeos.core.tr

// Every synced entity carries id + householdId; bookkeeping columns (created_at, version,
// deleted_at, server_updated_at) are handled by the Store, not by the models.

data class Household(val id: String = newId(), val name: String, val currency: String = "COP", val timezone: String = "America/Bogota", val ownerUid: String? = null)

data class Member(val householdId: String, val userKey: String, val displayName: String, val role: String = "OWNER")

// ───── Finanzas ─────
enum class AccountType(private val es: String, private val en: String) { CASH("Efectivo", "Cash"), BANK("Banco", "Bank"), CARD("Tarjeta", "Card"), SAVINGS("Ahorro", "Savings"); val label: String get() = tr(es, en) }
data class Account(val id: String = newId(), val householdId: String, val name: String, val type: AccountType = AccountType.CASH, val openingBalanceMinor: Long = 0, val archived: Boolean = false)

enum class CategoryKind(private val es: String, private val en: String) { EXPENSE("Gasto", "Expense"), INCOME("Ingreso", "Income"); val label: String get() = tr(es, en) }
data class Category(val id: String = newId(), val householdId: String, val name: String, val kind: CategoryKind, val color: String? = null, val isDefault: Boolean = false, val archived: Boolean = false)

enum class TxnType(private val es: String, private val en: String) { INCOME("Ingreso", "Income"), EXPENSE("Gasto", "Expense"), TRANSFER("Transferencia", "Transfer"); val label: String get() = tr(es, en) }
data class Txn(
    val id: String = newId(), val householdId: String, val type: TxnType, val amountMinor: Long,
    val accountId: String, val toAccountId: String? = null, val categoryId: String? = null,
    val occurredOn: String, val description: String? = null, val merchant: String? = null,
    val billId: String? = null, val billDueOn: String? = null, val shoppingListId: String? = null,
    val sourceType: String? = null, val sourceId: String? = null, val taxDeductible: Boolean = false,
)

data class Budget(val id: String = newId(), val householdId: String, val month: String, val categoryId: String, val limitMinor: Long)

data class Bill(
    val id: String = newId(), val householdId: String, val name: String, val payee: String? = null,
    val categoryId: String? = null, val accountId: String? = null, val expectedAmountMinor: Long? = null,
    val recurrenceRule: String? = null, val nextDueOn: String, val remindDaysBefore: Int = 2,
    val autopay: Boolean = false, val active: Boolean = true,
)

data class SavingsGoal(val id: String = newId(), val householdId: String, val name: String, val targetMinor: Long, val targetDate: String? = null, val accountId: String? = null)

// ───── Inventario ─────
data class Product(val id: String = newId(), val householdId: String, val name: String, val defaultUnit: String = "un", val category: String? = null, val barcode: String? = null)
data class StorageLocation(val id: String = newId(), val householdId: String, val name: String, val sortOrder: Int = 0)
data class InventoryItem(
    val id: String = newId(), val householdId: String, val productId: String, val locationId: String? = null,
    val quantityMilli: Long = 0, val unit: String = "un", val minQuantityMilli: Long? = null,
    val expiresOn: String? = null, val openedOn: String? = null,
)
enum class MovementReason(private val es: String, private val en: String) { PURCHASE("Compra", "Purchase"), CONSUME("Consumo", "Used"), ADJUST("Ajuste", "Adjustment"), EXPIRED("Vencido", "Expired"), DISCARD("Desechado", "Discarded"), MEAL("Comida", "Meal"); val label: String get() = tr(es, en) }
data class InventoryMovement(
    val id: String = newId(), val householdId: String, val inventoryItemId: String, val deltaMilli: Long,
    val reason: MovementReason, val sourceType: String? = null, val sourceId: String? = null, val occurredAt: Long,
)

// ───── Compras ─────
enum class ListStatus { ACTIVE, COMPLETED, ARCHIVED }
data class ShoppingList(val id: String = newId(), val householdId: String, val name: String, val storeName: String? = null, val status: ListStatus = ListStatus.ACTIVE, val completedAt: Long? = null)
enum class Priority(private val es: String, private val en: String) { LOW("Baja", "Low"), NORMAL("Normal", "Normal"), HIGH("Alta", "High"), URGENT("Urgente", "Urgent"); val label: String get() = tr(es, en) }
enum class ItemStatus(private val es: String, private val en: String) { PENDING("Pendiente", "Pending"), PURCHASED("Comprado", "Purchased"), SKIPPED("Descartado", "Skipped"); val label: String get() = tr(es, en) }
enum class ItemOrigin(private val es: String, private val en: String) { MANUAL("Manual", "Manual"), LOW_STOCK("Bajo inventario", "Low stock"), MEAL_PLAN("Plan de comidas", "Meal plan"); val label: String get() = tr(es, en) }
data class ShoppingItem(
    val id: String = newId(), val householdId: String, val listId: String, val productId: String? = null,
    val name: String, val quantityMilli: Long = 1000, val unit: String = "un", val priority: Priority = Priority.NORMAL,
    val estimatedPriceMinor: Long? = null, val actualPriceMinor: Long? = null, val status: ItemStatus = ItemStatus.PENDING,
    val origin: ItemOrigin = ItemOrigin.MANUAL, val purchasedAt: Long? = null, val sortOrder: Int = 0,
)

// ───── Tareas y recordatorios ─────
enum class TaskStatus(private val es: String, private val en: String) { TODO("Pendiente", "To do"), IN_PROGRESS("En progreso", "In progress"), DONE("Hecha", "Done"), CANCELLED("Cancelada", "Cancelled"); val label: String get() = tr(es, en) }
data class HomeTask(
    val id: String = newId(), val householdId: String, val seriesId: String? = null, val title: String,
    val description: String? = null, val area: String? = null, val priority: Priority = Priority.NORMAL,
    val status: TaskStatus = TaskStatus.TODO, val dueOn: String? = null, val dueTime: String? = null,
    val recurrenceRule: String? = null, val assigneeKey: String? = null, val completedAt: Long? = null,
)

enum class SourceType { BILL, TASK, INVENTORY, WASTE, MAINTENANCE, LAUNDRY, EVENT, REPAIR, MEAL }
data class Reminder(
    val id: String = newId(), val householdId: String, val title: String, val body: String? = null,
    val remindAt: Long, val recurrenceRule: String? = null, val sourceType: SourceType? = null,
    val sourceId: String? = null, val active: Boolean = true,
)

// ───── Comidas ─────
data class Recipe(val id: String = newId(), val householdId: String, val name: String, val servings: Int = 2, val prepMinutes: Int? = null, val instructions: String? = null)
data class RecipeIngredient(val id: String = newId(), val householdId: String, val recipeId: String, val productId: String, val quantityMilli: Long, val unit: String, val optional: Boolean = false)
enum class MealSlot(private val es: String, private val en: String) { BREAKFAST("Desayuno", "Breakfast"), LUNCH("Almuerzo", "Lunch"), DINNER("Cena", "Dinner"), SNACK("Snack", "Snack"); val label: String get() = tr(es, en) }
enum class MealStatus(private val es: String, private val en: String) { PLANNED("Planeada", "Planned"), COOKED("Preparada", "Cooked"), SKIPPED("Omitida", "Skipped"); val label: String get() = tr(es, en) }
data class MealPlanEntry(
    val id: String = newId(), val householdId: String, val plannedOn: String, val slot: MealSlot,
    val recipeId: String? = null, val note: String? = null, val servings: Int? = null, val status: MealStatus = MealStatus.PLANNED,
)

// ───── Calendario, lavandería, residuos ─────
data class CalendarEvent(
    val id: String = newId(), val householdId: String, val title: String, val description: String? = null,
    val location: String? = null, val startsAt: Long, val endsAt: Long? = null, val allDay: Boolean = false, val recurrenceRule: String? = null,
)

enum class ClothingType(private val es: String, private val en: String) { WHITES("Blancos", "Whites"), COLORS("Colores", "Colors"), DARKS("Oscuros", "Darks"), DELICATES("Delicados", "Delicates"), TOWELS("Toallas", "Towels"), BEDDING("Ropa de cama", "Bedding"), MIXED("Mixta", "Mixed"); val label: String get() = tr(es, en) }
enum class LaundryStatus(private val es: String, private val en: String) { WASHING("Lavando", "Washing"), DRYING("Secando", "Drying"), DONE("Lista", "Ready"); val label: String get() = tr(es, en) }
data class LaundryLoad(
    val id: String = newId(), val householdId: String, val startedAt: Long, val clothingType: ClothingType,
    val cycle: String? = null, val temperatureC: Int? = null, val cycleMinutes: Int? = null,
    val status: LaundryStatus = LaundryStatus.WASHING, val finishedAt: Long? = null, val costMinor: Long? = null, val notes: String? = null,
)

enum class WasteType(private val es: String, private val en: String) { GENERAL("Ordinarios", "General waste"), RECYCLABLE("Aprovechables", "Recyclables"), ORGANIC("Orgánicos", "Organic"), HAZARDOUS("Peligrosos", "Hazardous"), BULKY("Voluminosos", "Bulky items"); val label: String get() = tr(es, en) }
data class WasteSchedule(
    val id: String = newId(), val householdId: String, val wasteType: WasteType, val recurrenceRule: String,
    val anchorOn: String, val collectionTime: String? = null, val remindMinutesBefore: Int = 60, val notes: String? = null, val active: Boolean = true,
)

// ───── Mantenimiento y documentos ─────
data class Asset(
    val id: String = newId(), val householdId: String, val name: String, val area: String? = null, val brand: String? = null,
    val model: String? = null, val serialNumber: String? = null, val purchasedOn: String? = null, val warrantyUntil: String? = null, val notes: String? = null,
)
enum class Severity(private val es: String, private val en: String) { LOW("Baja", "Low"), MEDIUM("Media", "Medium"), HIGH("Alta", "High"), CRITICAL("Crítica", "Critical"); val label: String get() = tr(es, en) }
enum class RepairStatus(private val es: String, private val en: String) { REPORTED("Reportada", "Reported"), SCHEDULED("Programada", "Scheduled"), IN_PROGRESS("En curso", "In progress"), RESOLVED("Resuelta", "Resolved"), CANCELLED("Cancelada", "Cancelled"); val label: String get() = tr(es, en) }
data class Repair(
    val id: String = newId(), val householdId: String, val assetId: String? = null, val title: String, val description: String? = null,
    val severity: Severity = Severity.MEDIUM, val status: RepairStatus = RepairStatus.REPORTED, val reportedOn: String,
    val scheduledOn: String? = null, val resolvedOn: String? = null, val provider: String? = null, val costMinor: Long? = null,
)
data class MaintenancePlan(
    val id: String = newId(), val householdId: String, val assetId: String? = null, val title: String,
    val recurrenceRule: String, val nextDueOn: String, val estimatedCostMinor: Long? = null, val active: Boolean = true,
)
enum class DocType(private val es: String, private val en: String) { INVOICE("Factura", "Invoice"), WARRANTY("Garantía", "Warranty"), CONTRACT("Contrato", "Contract"), RECEIPT("Recibo", "Receipt"), TAX("Impuestos", "Taxes"), OTHER("Otro", "Other"); val label: String get() = tr(es, en) }
data class HomeDocument(
    val id: String = newId(), val householdId: String, val title: String, val type: DocType, val fileName: String,
    val mimeType: String, val sizeBytes: Long, val localPath: String, val issuedOn: String? = null, val expiresOn: String? = null,
    val linkedType: String? = null, val linkedId: String? = null,
)

data class ActivityEntry(val id: String, val entityType: String, val action: String, val summary: String, val actorKey: String?, val createdAt: Long)
