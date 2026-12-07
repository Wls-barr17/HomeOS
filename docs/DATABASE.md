# HomeOS — Data model

Version 1.0 · 2026-12-06 · Local: SQLite (`homeos_local.db`, `SQLiteOpenHelper`, schema v2) · Cloud: Cloud Firestore

SQLite is the source of truth on the device. Each syncable table has a Firestore collection with **the same column names (snake_case)**, under `households/{hid}/…` (see [ARCHITECTURE.md](ARCHITECTURE.md) §4).

## 1. Conventions

| Convention | Rule |
|---|---|
| IDs | `TEXT` with a UUID (`UUID.randomUUID()`), generated on the phone. It is also the Firestore document ID. The v1 tables (`users`, `records`) keep their `INTEGER AUTOINCREMENT`. |
| Ownership | Every business table has `household_id`. `Store.list` always filters by it and excludes deleted rows. |
| Common columns | `created_by TEXT`, `created_at INTEGER`, `updated_at INTEGER`, `deleted_at INTEGER` (soft delete), `version INTEGER`, `server_updated_at INTEGER` (Firestore timestamp of the latest version received). Abbreviated below as `/* comunes */`. |
| Instants | `INTEGER` in Unix milliseconds (UTC). |
| Calendar dates | `TEXT` in `YYYY-MM-DD` format (due dates, meals). The time zone is the household's. |
| Money | `INTEGER` in minor units (`*_minor`), same as v1. The currency is in `household`. |
| Quantities | `INTEGER` in thousandths (`quantity_milli`: 1.5 kg = 1500) + `unit TEXT`. `REAL` is avoided so rounding errors don't accumulate. |
| Booleans | `INTEGER` 0/1. |
| Enumerations | `TEXT` + `CHECK (x IN (…))`. |
| Recurrence | `recurrence_rule TEXT` with an RRULE, e.g. `FREQ=MONTHLY;BYMONTHDAY=5`. |
| Foreign keys | `PRAGMA foreign_keys` is on (already done in `onConfigure`). |

```sql
/* comunes */
created_by TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
deleted_at INTEGER, version INTEGER NOT NULL DEFAULT 1, server_updated_at INTEGER
```

## 2. Diagram (core)

```mermaid
erDiagram
  USERS ||--o{ HOUSEHOLD_MEMBER : "local account"
  HOUSEHOLD ||--o{ HOUSEHOLD_MEMBER : has
  HOUSEHOLD ||--o{ ACCOUNT : has
  HOUSEHOLD ||--o{ CATEGORY : has
  ACCOUNT ||--o{ FIN_TRANSACTION : records
  CATEGORY ||--o{ FIN_TRANSACTION : classifies
  CATEGORY ||--o{ BUDGET : limits
  BILL ||--o{ FIN_TRANSACTION : "payment of"
  PRODUCT ||--o{ INVENTORY_ITEM : "stock of"
  STORAGE_LOCATION ||--o{ INVENTORY_ITEM : stores
  INVENTORY_ITEM ||--o{ INVENTORY_MOVEMENT : history
  SHOPPING_LIST ||--o{ SHOPPING_ITEM : contains
  PRODUCT ||--o{ SHOPPING_ITEM : references
  SHOPPING_LIST ||--o| FIN_TRANSACTION : "generates expense"
  HOUSEHOLD ||--o{ TASK : has
  HOUSEHOLD ||--o{ REMINDER : has
```

## 3. Schema

`DATABASE_VERSION = 2`. The full DDL is in [`data/db/Schema.kt`](../app/src/main/java/com/homeos/homeos/data/db/Schema.kt) and is the only source of truth; this is just a summary.

- `onCreate` creates the v1 tables (`users`, `records`) and then the whole v2 schema.
- `onUpgrade` (1 → 2) adds `records.migrated_entity` and creates the v2 schema. Data is migrated at sign-in (§5), because the migration needs to know which household it belongs to.
- Each business table has an index `<table>_live (household_id, deleted_at)`.
- **There are no business UNIQUE indexes:** two offline phones could create the same product or budget and sync would fail. The services prevent duplicates (ADR-11).

## 4. Tables

| Table | Firestore collection | Main columns (besides `id`, `household_id` and the common ones) |
|---|---|---|
| `household` | `households/{hid}` | name, currency (COP), timezone (America/Bogota), owner_uid |
| `household_member` | `members/{uid}` | user_key, display_name, role (OWNER/ADMIN/MEMBER), joined_at |
| `sync_outbox` | — (local) | collection, entity_id, payload (row JSON), attempts, last_error |
| `sync_state` | — (local) | collection, cursor_ms (latest `server_updated_at` received) |
| `activity_log` | `activity` | actor_key, entity_type, entity_id, action (CREATE/UPDATE/DELETE/AUTOMATION), summary |
| `account` | `accounts` | name, type (CASH/BANK/SAVINGS/CREDIT/OTHER), opening_balance_minor, archived |
| `category` | `categories` | parent_id, name, kind (EXPENSE/INCOME), color, icon, is_default, archived |
| `fin_transaction` | `transactions` | type (INCOME/EXPENSE/TRANSFER), amount_minor, account_id, to_account_id, category_id, occurred_on, description, merchant, tax_deductible, bill_id, bill_due_on, shopping_list_id, source_type, source_id |
| `budget` | `budgets` | category_id, month (YYYY-MM), limit_minor |
| `bill` | `bills` | name, payee, category_id, expected_amount_minor, recurrence_rule, next_due_on, remind_days_before, account_id, autopay, active |
| `savings_goal` | `savingsGoals` | name, target_minor, target_date, account_id |
| `product` | `products` | name, category, default_unit, barcode |
| `storage_location` | `locations` | name, sort_order |
| `inventory_item` | `inventoryItems` | product_id, location_id, quantity_milli, unit, min_quantity_milli, expires_on, opened_on |
| `inventory_movement` | `inventoryMovements` | inventory_item_id, delta_milli, reason, occurred_at, source_type, source_id |
| `shopping_list` | `shoppingLists` | name, store_name, status (ACTIVE/COMPLETED/ARCHIVED), completed_at (the generated expense points to the list via `fin_transaction.shopping_list_id`) |
| `shopping_item` | `shoppingItems` | list_id, product_id, name, quantity_milli, unit, priority, status (PENDING/PURCHASED/SKIPPED), estimated_price_minor (per unit), actual_price_minor (line total), origin (MANUAL/LOW_STOCK/MEAL_PLAN), purchased_at, sort_order |
| `task` | `tasks` | title, description, area, priority, status (TODO/IN_PROGRESS/DONE/CANCELLED), due_on, due_time, recurrence_rule, series_id, assignee_key, completed_at |
| `reminder` | `reminders` | title, body, remind_at, recurrence_rule, source_type, source_id, active |
| `recipe` | `recipes` | name, servings, prep_minutes, instructions |
| `recipe_ingredient` | `recipeIngredients` | recipe_id, product_id, quantity_milli, unit, optional |
| `meal_plan_entry` | `mealPlan` | planned_on, slot (BREAKFAST/LUNCH/DINNER/SNACK), recipe_id or note, servings, status (PLANNED/COOKED/SKIPPED) |
| `calendar_event` | `events` | title, description, location, starts_at, ends_at, all_day, recurrence_rule |
| `laundry_load` | `laundryLoads` | started_at, clothing_type, cycle, temperature_c, cycle_minutes, status (WASHING/DRYING/DONE), finished_at, cost_minor, notes |
| `waste_schedule` | `wasteSchedules` | waste_type, recurrence_rule, anchor_on, collection_time, remind_minutes_before, notes, active |
| `asset` | `assets` | name, area, brand, model, serial_number, purchased_on, warranty_until, notes |
| `repair` | `repairs` | asset_id, title, description, severity, status, reported_on, scheduled_on, resolved_on, provider, cost_minor |
| `maintenance_plan` | `maintenancePlans` | asset_id, title, recurrence_rule, next_due_on, estimated_cost_minor, active |
| `document` | `documents` | title, type, file_name, mime_type, size_bytes, local_path, issued_on, expires_on, linked_type, linked_id |

The exact column names and their `CHECK`s are in `Schema.kt`. Collections are synced in `Schema.SYNCED` order (parents before children).

**Pending (phase 4):** `store`, `store_product`, `price_observation` for store prices. The monthly report isn't stored: it is computed when opened.

## 5. Migration of v1 records

It is run by `HouseholdService.migrateLocal` (local records) and `AuthService` (v1 records in Firestore, only once per account) at sign-in. The original row is kept and marked with `migrated_entity = 'table:id'`; the generic form no longer shows it.

Category, account and list names below are the seed records (§6); they are created in the active language — the Spanish name is shown in parentheses.

| `records.module` | Target | Mapping |
|---|---|---|
| `finance` | `fin_transaction` | income→INCOME ("Other income" / "Otros ingresos"), expense→EXPENSE ("Other" / "Otros"), saving→TRANSFER from Cash to Savings; date = `due_date` or the creation date. `avoided` goes to the generic **Avoided expenses** module. Zero amounts are not migrated. |
| `payments` | `fin_transaction` | EXPENSE, category "Other" ("Otros"). |
| `subscriptions` | `bill` | Expected amount, `FREQ=MONTHLY;BYMONTHDAY=<day>`, category "Subscriptions" ("Suscripciones"); Paused/Completed → inactive. |
| `budgets` | `budget` | Category named after the title (created if it doesn't exist); current month. |
| `groceries`, `home_shopping` | `shopping_item` | Lists "Groceries" ("Mercado") and "Home shopping" ("Compras del hogar"); Purchased→PURCHASED, Discarded→SKIPPED. |
| `inventory`, `pantry` | `product` + `inventory_item` | 1 unit; in `pantry` the date is the expiration date and it goes to "Pantry" ("Despensa"). |
| `tasks` | `task` | In progress→IN_PROGRESS, Completed→DONE, everything else→TODO. |
| `reminders` | `reminder` | `due_date` at 9:00; no date or in the past → inactive. |
| `habits`, `goals`, `avoided` | stay in `records` | Still use the generic form ("More → Other records"). |
| `savings`, `categories`, `reports`, `laundry`, `maintenance`, `calendar` | stay in `records` | They already have their own screen; if the account had records from these modules, they appear in "Other records" so they aren't hidden. |

Test: `HomeIntegrationTest.migratesV1RecordsIntoTypedTablesWithoutLosingAnything` creates a real v1 database, signs in twice and checks every mapping and that nothing is duplicated.

## 6. Seed data when a household is created

Names are created in the active language and declared in `Defaults` (`data/service/Defaults.kt`). When the language changes, records that still have a default name (in either language) are renamed; names the user changed are left alone. The default household name ("Laura's home" / "Hogar de Laura") follows the same rule.

- **Accounts:** Cash, Savings (Efectivo, Ahorros).
- **Expense categories:** Groceries, Utilities, Rent & HOA fees, Transportation, Health, Cleaning & household, Maintenance, Entertainment, Subscriptions, Education, Other (Mercado, Servicios públicos, Arriendo/Administración, Transporte, Salud, Aseo y hogar, Mantenimiento, Entretenimiento, Suscripciones, Educación, Otros).
- **Income categories:** Salary, Other income (Salario, Otros ingresos).
- **Locations:** Fridge, Freezer, Pantry, Bathroom, Laundry room (Nevera, Congelador, Despensa, Baño, Lavandería).
- **Shopping lists:** Groceries (Mercado); "Home shopping" (Compras del hogar) is created by the v1 migration when needed.

## 7. Application integrity rules

Enforced by the services (and by the Firestore rules where possible):

1. Every write goes through `Store` and, in cloud sessions, leaves its entry in `sync_outbox` in the same transaction.
2. Product name unique per household (case-insensitive); one budget per category and month (saving again updates it); one payment per bill due date.
3. A transfer needs a different target account; income and expenses need a category of the same kind.
4. `inventory_item.quantity_milli` never goes below 0; each change creates its `inventory_movement` in the same transaction.
5. Paying a bill creates the expense and advances `next_due_on` according to the RRULE in the same transaction; a non-repeating bill becomes inactive.
6. Deletion is soft (`deleted_at`); a category in use is archived instead of deleted.
7. Seed records are looked up with `Defaults.X.matches(name)` (either language), never by a literal name.

## 8. Key queries


```sql
-- Budget usage for the month
SELECT b.category_id, b.limit_minor, COALESCE(SUM(t.amount_minor), 0) AS spent_minor
FROM budget b
LEFT JOIN fin_transaction t
  ON t.household_id = b.household_id AND t.category_id = b.category_id
 AND t.type = 'EXPENSE' AND t.deleted_at IS NULL
 AND substr(t.occurred_on, 1, 7) = b.month
WHERE b.household_id = ? AND b.month = ? AND b.deleted_at IS NULL
GROUP BY b.category_id, b.limit_minor;

-- Low-stock products
SELECT p.id, p.name, SUM(i.quantity_milli) AS qty, MAX(i.min_quantity_milli) AS min_qty
FROM inventory_item i JOIN product p ON p.id = i.product_id
WHERE i.household_id = ? AND i.deleted_at IS NULL AND i.min_quantity_milli IS NOT NULL
GROUP BY p.id, p.name
HAVING SUM(i.quantity_milli) <= MAX(i.min_quantity_milli);

-- Upcoming inventory expirations (7 days)
SELECT * FROM inventory_item
WHERE household_id = ? AND deleted_at IS NULL AND expires_on IS NOT NULL
  AND expires_on <= date('now', '+7 days')
ORDER BY expires_on;
```
