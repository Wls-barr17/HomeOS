# Home Management — Modelo de datos

Versión 1.0 · 2026-12-06 · Local: SQLite (`homeos_local.db`, `SQLiteOpenHelper`, esquema v2) · Nube: Cloud Firestore

SQLite es la fuente de verdad en el dispositivo. Cada tabla sincronizable tiene una colección en Firestore con **los mismos nombres de columna (snake_case)**, bajo `households/{hid}/…` (ver [ARCHITECTURE.md](ARCHITECTURE.md) §4).

## 1. Convenciones

| Convención | Regla |
|---|---|
| IDs | `TEXT` con UUID (`UUID.randomUUID()`), generado en el teléfono. Es también el ID del documento en Firestore. Las tablas v1 (`users`, `records`) conservan su `INTEGER AUTOINCREMENT`. |
| Pertenencia | Toda tabla de negocio tiene `household_id`. `Store.list` siempre filtra por él y excluye filas borradas. |
| Columnas comunes | `created_by TEXT`, `created_at INTEGER`, `updated_at INTEGER`, `deleted_at INTEGER` (borrado lógico), `version INTEGER`, `server_updated_at INTEGER` (sello de tiempo de Firestore de la última versión recibida). Abajo se abrevian como `/* comunes */`. |
| Instantes | `INTEGER` en milisegundos Unix (UTC). |
| Fechas de calendario | `TEXT` en formato `YYYY-MM-DD` (vencimientos, comidas). La zona horaria es la del hogar. |
| Dinero | `INTEGER` en unidades menores (`*_minor`), igual que en v1. La moneda está en `household`. |
| Cantidades | `INTEGER` en milésimas (`quantity_milli`: 1,5 kg = 1500) + `unit TEXT`. Se evita `REAL` para no acumular errores de redondeo. |
| Booleanos | `INTEGER` 0/1. |
| Enumeraciones | `TEXT` + `CHECK (x IN (…))`. |
| Recurrencia | `recurrence_rule TEXT` con una RRULE, p. ej. `FREQ=MONTHLY;BYMONTHDAY=5`. |
| Claves foráneas | `PRAGMA foreign_keys` está activo (ya lo hace `onConfigure`). |

```sql
/* comunes */
created_by TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
deleted_at INTEGER, version INTEGER NOT NULL DEFAULT 1, server_updated_at INTEGER
```

## 2. Diagrama (núcleo)

```mermaid
erDiagram
  USERS ||--o{ HOUSEHOLD_MEMBER : "cuenta local"
  HOUSEHOLD ||--o{ HOUSEHOLD_MEMBER : tiene
  HOUSEHOLD ||--o{ ACCOUNT : tiene
  HOUSEHOLD ||--o{ CATEGORY : tiene
  ACCOUNT ||--o{ FIN_TRANSACTION : registra
  CATEGORY ||--o{ FIN_TRANSACTION : clasifica
  CATEGORY ||--o{ BUDGET : limita
  BILL ||--o{ FIN_TRANSACTION : "pago de"
  PRODUCT ||--o{ INVENTORY_ITEM : "existencia de"
  STORAGE_LOCATION ||--o{ INVENTORY_ITEM : guarda
  INVENTORY_ITEM ||--o{ INVENTORY_MOVEMENT : historial
  SHOPPING_LIST ||--o{ SHOPPING_ITEM : contiene
  PRODUCT ||--o{ SHOPPING_ITEM : referencia
  SHOPPING_LIST ||--o| FIN_TRANSACTION : "genera gasto"
  HOUSEHOLD ||--o{ TASK : tiene
  HOUSEHOLD ||--o{ REMINDER : tiene
```

## 3. Esquema

`DATABASE_VERSION = 2`. El DDL completo está en [`data/db/Schema.kt`](../app/src/main/java/com/homeos/homeos/data/db/Schema.kt) y es la única fuente de verdad; aquí solo se resume.

- `onCreate` crea las tablas v1 (`users`, `records`) y luego todo el esquema v2.
- `onUpgrade` (1 → 2) agrega `records.migrated_entity` y crea el esquema v2. Los datos se migran al iniciar sesión (§5), porque la migración necesita saber a qué hogar pertenecen.
- Cada tabla de negocio tiene un índice `<tabla>_live (household_id, deleted_at)`.
- **No hay índices UNIQUE** de negocio: dos teléfonos offline podrían crear el mismo producto o presupuesto y la sincronización fallaría. Los servicios evitan los duplicados (ADR-11).

## 4. Tablas

| Tabla | Colección Firestore | Columnas principales (además de `id`, `household_id` y las comunes) |
|---|---|---|
| `household` | `households/{hid}` | name, currency (COP), timezone (America/Bogota), owner_uid |
| `household_member` | `members/{uid}` | user_key, display_name, role (OWNER/ADMIN/MEMBER), joined_at |
| `sync_outbox` | — (local) | collection, entity_id, payload (JSON de la fila), attempts, last_error |
| `sync_state` | — (local) | collection, cursor_ms (último `server_updated_at` recibido) |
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
| `shopping_list` | `shoppingLists` | name, store_name, status (ACTIVE/COMPLETED/ARCHIVED), completed_at (el gasto generado apunta a la lista con `fin_transaction.shopping_list_id`) |
| `shopping_item` | `shoppingItems` | list_id, product_id, name, quantity_milli, unit, priority, status (PENDING/PURCHASED/SKIPPED), estimated_price_minor (por unidad), actual_price_minor (total de la línea), origin (MANUAL/LOW_STOCK/MEAL_PLAN), purchased_at, sort_order |
| `task` | `tasks` | title, description, area, priority, status (TODO/IN_PROGRESS/DONE/CANCELLED), due_on, due_time, recurrence_rule, series_id, assignee_key, completed_at |
| `reminder` | `reminders` | title, body, remind_at, recurrence_rule, source_type, source_id, active |
| `recipe` | `recipes` | name, servings, prep_minutes, instructions |
| `recipe_ingredient` | `recipeIngredients` | recipe_id, product_id, quantity_milli, unit, optional |
| `meal_plan_entry` | `mealPlan` | planned_on, slot (BREAKFAST/LUNCH/DINNER/SNACK), recipe_id o note, servings, status (PLANNED/COOKED/SKIPPED) |
| `calendar_event` | `events` | title, description, location, starts_at, ends_at, all_day, recurrence_rule |
| `laundry_load` | `laundryLoads` | started_at, clothing_type, cycle, temperature_c, cycle_minutes, status (WASHING/DRYING/DONE), finished_at, cost_minor, notes |
| `waste_schedule` | `wasteSchedules` | waste_type, recurrence_rule, anchor_on, collection_time, remind_minutes_before, notes, active |
| `asset` | `assets` | name, area, brand, model, serial_number, purchased_on, warranty_until, notes |
| `repair` | `repairs` | asset_id, title, description, severity, status, reported_on, scheduled_on, resolved_on, provider, cost_minor |
| `maintenance_plan` | `maintenancePlans` | asset_id, title, recurrence_rule, next_due_on, estimated_cost_minor, active |
| `document` | `documents` | title, type, file_name, mime_type, size_bytes, local_path, issued_on, expires_on, linked_type, linked_id |

Los nombres exactos de columnas y sus `CHECK` están en `Schema.kt`. Las colecciones se sincronizan en el orden de `Schema.SYNCED` (padres antes que hijos).

**Pendiente (fase 4):** `store`, `store_product`, `price_observation` para precios de tiendas. El reporte mensual no se guarda: se calcula al abrirlo.

## 5. Migración de los registros v1

La ejecuta `HouseholdService.migrateLocal` (registros locales) y `AuthService` (registros v1 en Firestore, una sola vez por cuenta) al iniciar sesión. La fila original se conserva y se marca con `migrated_entity = 'tabla:id'`; el formulario genérico ya no la muestra.

| `records.module` | Destino | Mapeo |
|---|---|---|
| `finance` | `fin_transaction` | income→INCOME ("Otros ingresos"), expense→EXPENSE ("Otros"), saving→TRANSFER de Efectivo a Ahorros; fecha = `due_date` o la de creación. `avoided` pasa al módulo genérico **Gastos evitados**. Montos en 0 no se migran. |
| `payments` | `fin_transaction` | EXPENSE, categoría "Otros". |
| `subscriptions` | `bill` | Monto esperado, `FREQ=MONTHLY;BYMONTHDAY=<día>`, categoría "Suscripciones"; Pausado/Completado → inactiva. |
| `budgets` | `budget` | Categoría con el nombre del título (se crea si no existe); mes actual. |
| `groceries`, `home_shopping` | `shopping_item` | Listas "Mercado" y "Compras del hogar"; Comprado→PURCHASED, Descartado→SKIPPED. |
| `inventory`, `pantry` | `product` + `inventory_item` | 1 un; en `pantry` la fecha es el vencimiento y va a "Despensa". |
| `tasks` | `task` | En progreso→IN_PROGRESS, Completado→DONE, resto→TODO. |
| `reminders` | `reminder` | `due_date` a las 9:00; sin fecha o en el pasado → inactivo. |
| `habits`, `goals`, `avoided` | se quedan en `records` | Siguen con el formulario genérico ("Más → Otros registros"). |
| `savings`, `categories`, `reports`, `laundry`, `maintenance`, `calendar` | se quedan en `records` | Ya tienen pantalla propia; si la cuenta tenía registros de estos módulos, aparecen en "Otros registros" para no ocultarlos. |

Prueba: `HomeIntegrationTest.migratesV1RecordsIntoTypedTablesWithoutLosingAnything` crea una base v1 real, inicia sesión dos veces y verifica cada mapeo y que no se duplica nada.

## 6. Datos semilla al crear un hogar

- **Cuentas:** Efectivo, Ahorros.
- **Categorías de gasto:** Mercado, Servicios públicos, Arriendo/Administración, Transporte, Salud, Aseo y hogar, Mantenimiento, Entretenimiento, Suscripciones, Educación, Otros.
- **Categorías de ingreso:** Salario, Otros ingresos.
- **Ubicaciones:** Nevera, Congelador, Despensa, Baño, Lavandería.

## 7. Reglas de integridad de la aplicación

Las aplican los servicios (y las reglas de Firestore donde se puede):

1. Toda escritura pasa por `Store` y, en sesiones de nube, deja su entrada en `sync_outbox` en la misma transacción.
2. Nombre de producto único por hogar (sin distinguir mayúsculas); un presupuesto por categoría y mes (guardar de nuevo lo actualiza); un pago por vencimiento de factura.
3. Una transferencia necesita cuenta de destino distinta; ingresos y gastos necesitan categoría del mismo tipo.
4. `inventory_item.quantity_milli` nunca baja de 0; cada cambio crea su `inventory_movement` en la misma transacción.
5. Pagar una factura crea el gasto y avanza `next_due_on` según la RRULE en la misma transacción; una factura sin repetición queda inactiva.
6. Borrar es lógico (`deleted_at`); una categoría en uso se archiva en vez de borrarse.

## 8. Consultas clave


```sql
-- Consumo del presupuesto del mes
SELECT b.category_id, b.limit_minor, COALESCE(SUM(t.amount_minor), 0) AS spent_minor
FROM budget b
LEFT JOIN fin_transaction t
  ON t.household_id = b.household_id AND t.category_id = b.category_id
 AND t.type = 'EXPENSE' AND t.deleted_at IS NULL
 AND substr(t.occurred_on, 1, 7) = b.month
WHERE b.household_id = ? AND b.month = ? AND b.deleted_at IS NULL
GROUP BY b.category_id, b.limit_minor;

-- Productos con bajo inventario
SELECT p.id, p.name, SUM(i.quantity_milli) AS qty, MAX(i.min_quantity_milli) AS min_qty
FROM inventory_item i JOIN product p ON p.id = i.product_id
WHERE i.household_id = ? AND i.deleted_at IS NULL AND i.min_quantity_milli IS NOT NULL
GROUP BY p.id, p.name
HAVING SUM(i.quantity_milli) <= MAX(i.min_quantity_milli);

-- Próximos vencimientos de inventario (7 días)
SELECT * FROM inventory_item
WHERE household_id = ? AND deleted_at IS NULL AND expires_on IS NOT NULL
  AND expires_on <= date('now', '+7 days')
ORDER BY expires_on;
```
