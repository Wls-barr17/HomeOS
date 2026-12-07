package com.homeos.homeos.domain

import com.homeos.homeos.core.newId

// Every synced entity carries id + householdId; bookkeeping columns (created_at, version,
// deleted_at, server_updated_at) are handled by the Store, not by the models.

data class Household(val id: String = newId(), val name: String, val currency: String = "COP", val timezone: String = "America/Bogota", val ownerUid: String? = null)

data class Member(val householdId: String, val userKey: String, val displayName: String, val role: String = "OWNER")

// ───── Finanzas ─────
enum class AccountType(val label: String) { CASH("Efectivo"), BANK("Banco"), CARD("Tarjeta"), SAVINGS("Ahorro") }
data class Account(val id: String = newId(), val householdId: String, val name: String, val type: AccountType = AccountType.CASH, val openingBalanceMinor: Long = 0, val archived: Boolean = false)

enum class CategoryKind(val label: String) { EXPENSE("Gasto"), INCOME("Ingreso") }
data class Category(val id: String = newId(), val householdId: String, val name: String, val kind: CategoryKind, val color: String? = null, val isDefault: Boolean = false, val archived: Boolean = false)

enum class TxnType(val label: String) { INCOME("Ingreso"), EXPENSE("Gasto"), TRANSFER("Transferencia") }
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
enum class MovementReason(val label: String) { PURCHASE("Compra"), CONSUME("Consumo"), ADJUST("Ajuste"), EXPIRED("Vencido"), DISCARD("Desechado"), MEAL("Comida") }
data class InventoryMovement(
    val id: String = newId(), val householdId: String, val inventoryItemId: String, val deltaMilli: Long,
    val reason: MovementReason, val sourceType: String? = null, val sourceId: String? = null, val occurredAt: Long,
)

// ───── Compras ─────
enum class ListStatus { ACTIVE, COMPLETED, ARCHIVED }
data class ShoppingList(val id: String = newId(), val householdId: String, val name: String, val storeName: String? = null, val status: ListStatus = ListStatus.ACTIVE, val completedAt: Long? = null)
enum class Priority(val label: String) { LOW("Baja"), NORMAL("Normal"), HIGH("Alta"), URGENT("Urgente") }
enum class ItemStatus(val label: String) { PENDING("Pendiente"), PURCHASED("Comprado"), SKIPPED("Descartado") }
enum class ItemOrigin(val label: String) { MANUAL("Manual"), LOW_STOCK("Bajo inventario"), MEAL_PLAN("Plan de comidas") }
data class ShoppingItem(
    val id: String = newId(), val householdId: String, val listId: String, val productId: String? = null,
    val name: String, val quantityMilli: Long = 1000, val unit: String = "un", val priority: Priority = Priority.NORMAL,
    val estimatedPriceMinor: Long? = null, val actualPriceMinor: Long? = null, val status: ItemStatus = ItemStatus.PENDING,
    val origin: ItemOrigin = ItemOrigin.MANUAL, val purchasedAt: Long? = null, val sortOrder: Int = 0,
)

// ───── Tareas y recordatorios ─────
enum class TaskStatus(val label: String) { TODO("Pendiente"), IN_PROGRESS("En progreso"), DONE("Hecha"), CANCELLED("Cancelada") }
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
enum class MealSlot(val label: String) { BREAKFAST("Desayuno"), LUNCH("Almuerzo"), DINNER("Cena"), SNACK("Snack") }
enum class MealStatus(val label: String) { PLANNED("Planeada"), COOKED("Preparada"), SKIPPED("Omitida") }
data class MealPlanEntry(
    val id: String = newId(), val householdId: String, val plannedOn: String, val slot: MealSlot,
    val recipeId: String? = null, val note: String? = null, val servings: Int? = null, val status: MealStatus = MealStatus.PLANNED,
)

// ───── Calendario, lavandería, residuos ─────
data class CalendarEvent(
    val id: String = newId(), val householdId: String, val title: String, val description: String? = null,
    val location: String? = null, val startsAt: Long, val endsAt: Long? = null, val allDay: Boolean = false, val recurrenceRule: String? = null,
)

enum class ClothingType(val label: String) { WHITES("Blancos"), COLORS("Colores"), DARKS("Oscuros"), DELICATES("Delicados"), TOWELS("Toallas"), BEDDING("Ropa de cama"), MIXED("Mixta") }
enum class LaundryStatus(val label: String) { WASHING("Lavando"), DRYING("Secando"), DONE("Lista") }
data class LaundryLoad(
    val id: String = newId(), val householdId: String, val startedAt: Long, val clothingType: ClothingType,
    val cycle: String? = null, val temperatureC: Int? = null, val cycleMinutes: Int? = null,
    val status: LaundryStatus = LaundryStatus.WASHING, val finishedAt: Long? = null, val costMinor: Long? = null, val notes: String? = null,
)

enum class WasteType(val label: String) { GENERAL("Ordinarios"), RECYCLABLE("Aprovechables"), ORGANIC("Orgánicos"), HAZARDOUS("Peligrosos"), BULKY("Voluminosos") }
data class WasteSchedule(
    val id: String = newId(), val householdId: String, val wasteType: WasteType, val recurrenceRule: String,
    val anchorOn: String, val collectionTime: String? = null, val remindMinutesBefore: Int = 60, val notes: String? = null, val active: Boolean = true,
)

// ───── Mantenimiento y documentos ─────
data class Asset(
    val id: String = newId(), val householdId: String, val name: String, val area: String? = null, val brand: String? = null,
    val model: String? = null, val serialNumber: String? = null, val purchasedOn: String? = null, val warrantyUntil: String? = null, val notes: String? = null,
)
enum class Severity(val label: String) { LOW("Baja"), MEDIUM("Media"), HIGH("Alta"), CRITICAL("Crítica") }
enum class RepairStatus(val label: String) { REPORTED("Reportada"), SCHEDULED("Programada"), IN_PROGRESS("En curso"), RESOLVED("Resuelta"), CANCELLED("Cancelada") }
data class Repair(
    val id: String = newId(), val householdId: String, val assetId: String? = null, val title: String, val description: String? = null,
    val severity: Severity = Severity.MEDIUM, val status: RepairStatus = RepairStatus.REPORTED, val reportedOn: String,
    val scheduledOn: String? = null, val resolvedOn: String? = null, val provider: String? = null, val costMinor: Long? = null,
)
data class MaintenancePlan(
    val id: String = newId(), val householdId: String, val assetId: String? = null, val title: String,
    val recurrenceRule: String, val nextDueOn: String, val estimatedCostMinor: Long? = null, val active: Boolean = true,
)
enum class DocType(val label: String) { INVOICE("Factura"), WARRANTY("Garantía"), CONTRACT("Contrato"), RECEIPT("Recibo"), TAX("Impuestos"), OTHER("Otro") }
data class HomeDocument(
    val id: String = newId(), val householdId: String, val title: String, val type: DocType, val fileName: String,
    val mimeType: String, val sizeBytes: Long, val localPath: String, val issuedOn: String? = null, val expiresOn: String? = null,
    val linkedType: String? = null, val linkedId: String? = null,
)

data class ActivityEntry(val id: String, val entityType: String, val action: String, val summary: String, val actorKey: String?, val createdAt: Long)
