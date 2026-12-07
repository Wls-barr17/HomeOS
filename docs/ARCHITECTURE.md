# HomeOS — Architecture

Version 1.0 · 2026-12-06 · Status: implemented (phases 0–3)

Stack chosen by the owner: **local SQLite (`SQLiteOpenHelper`) + Firebase in the cloud.** Room, Supabase and a custom backend are not used.

## 1. Overview

```mermaid
flowchart LR
  subgraph Android
    UI[Compose UI · screens] --> VM[HomeViewModel · navigation and state]
    VM --> SVC[Services per module · automations]
    SVC --> STORE[Store · only write path]
    STORE --> DB[(SQLite · HomeDatabase v2)]
    STORE --> OUTBOX[(sync_outbox)]
    STORE -->|changed tables notice| VM
    SYNC[SyncEngine · SyncWorker] --> OUTBOX
    ALARM[ReminderScheduler · AlarmManager] --> DB
    DAILY[DailyWorker · 8:00] --> SVC
  end
  SYNC -->|Firebase SDK| FS[(Cloud Firestore)]
  Android -->|login| AUTH[Firebase Auth]
```

If `app/google-services.json` doesn't exist, the app runs in **local mode**: same SQLite database, same screens, no sync (and no outbox).

## 2. Decisions

| # | Decision | Rationale |
|---|---|---|
| ADR-1 | **SQLite is the source of truth.** The UI only reads from SQLite; Firestore is the cloud copy. | Full offline support and relational queries (budgets, inventory, reports). |
| ADR-2 | **`SQLiteOpenHelper`** with typed tables per module (schema v2). The generic v1 `records` table is kept. | Owner's decision; typed tables let modules connect to each other. |
| ADR-3 | **`Table<T>` mappers + one `Store`** instead of a DAO per table. Each table is a small object in `data/db/Tables.kt` (row ↔ model). | A single write path guarantees the row, outbox and history are written together. |
| ADR-4 | **Reactivity without Room:** `Store` emits the names of the touched tables after each commit; `store.observe(...)` / `vm.query(...)` re-queries on the notice. | Reactive UI without adding Room. |
| ADR-5 | **Text UUID IDs**, equal to the Firestore document ID. | Create records offline without collisions. |
| ADR-6 | **Everything belongs to a household** (`household_id`). `Store.list` always filters by household and excludes deleted rows. | Multiple members later without a redesign. |
| ADR-7 | **Custom sync** (outbox → batches; incremental pull by `server_updated_at`). Last write wins. | Firestore doesn't sync SQLite on its own. |
| ADR-8 | **Automations on the phone**, inside the same SQLite transaction. | They work offline and without a server. |
| ADR-9 | **No Cloud Functions for now.** The monthly report is generated on the phone and shared by email with the Share button. | Avoids the Blaze plan; automatic delivery waits until it's enabled. |
| ADR-10 | **RRULE recurrences** (subset: DAILY/WEEKLY/MONTHLY/YEARLY, INTERVAL, BYDAY, BYMONTHDAY). Monthly ones are pinned with `BYMONTHDAY` so the 31st doesn't drift to the 28th. | One format for tasks, bills, waste, maintenance, events and reminders. |
| ADR-11 | **Uniqueness in services, not UNIQUE indexes** (product name, budget per category/month, payment per due date). | Two offline phones could create the same item and the index would break sync. |
| ADR-12 | **Manual DI** with `AppContainer` (no Hilt). | Few dependencies; enough for a single module. |
| ADR-13 | **Security in the Firestore rules:** members only, server timestamp required, no hard deletes. | Without a backend, the rules are the server-side barrier. |
| ADR-14 | **Currency per household (COP or USD)** in `household.currency`; `Money.format` uses the active currency. Amounts are always stored in minor units and changing currency doesn't convert them. | Consistent formatting across the app without duplicating money columns. |
| ADR-15 | **Bilingual UI (EN/ES) with inline `tr(es, en)`**; language stored per device; seed records described in `Defaults` and matched in either language, renamed when the language changes. | Both texts side by side keep every screen translatable without resource-ID plumbing in a single-developer codebase; lookups never depend on the display name. |

## 3. Android app

### 3.1 Packages (`app/src/main/java/com/homeos/homeos`)

```
HomeApp.kt            Application + AppContainer (manual DI) + DashboardPrefs
MainActivity.kt       Single Activity; opens destinations from notifications
core/                 I18n.kt (active language, tr), Formats.kt (Money COP, Qty in thousandths, Dates in America/Bogota time zone, newId), Recurrence.kt, PasswordHasher.kt
domain/               Models.kt (models for all modules), HomeModels.kt (v1), AppearanceSettings.kt
data/
  HomeDatabase.kt     creates/migrates the schema; v1 API (users, records) for local mode and the generic form
  db/                 Schema.kt (v2 DDL), Tables.kt (mappers), Store.kt (writes, outbox, history, observation)
  service/            Finance, Inventory, Shopping, Task, Meal, Reminder, Home (laundry, waste, events),
                      Maintenance, Document, Calendar, Dashboard, Report, Household (household, seed, migration), Auth,
                      Defaults (seed record names in both languages)
  sync/               SyncEngine.kt (Firestore push/pull), Workers.kt (SyncWorker, DailyWorker)
  FirebaseHomeRepository.kt  Firebase Auth + v1 records in the cloud (only for migration and generic modules)
notifications/        Notifier (channels, actions), ReminderScheduler (AlarmManager), alarm and boot receivers
presentation/
  HomeViewModel.kt    session, navigation stack, messages, run/load on IO
  Queries.kt          vm.query(tables…) { query } → State that updates itself
  HomeOSApp.kt        root, bottom bar / side rail (≥ 600 dp), More screen, sign-in
  components/         shared components (cards, rows, forms, money/date/time/recurrence fields)
  screens/            Dashboard, Finances, Shopping, Inventory, Tasks/Reminders, Meals/Recipes,
                      Home (calendar, laundry, waste, maintenance, documents), Account (reports, history, settings, v1 records)
```

### 3.2 Technologies

| Need | Choice |
|---|---|
| UI | Jetpack Compose + Material 3; custom navigation with a stack in `HomeViewModel` |
| State | `ViewModel` + `StateFlow` / Compose `State` |
| Concurrency | Coroutines + Flow; SQLite reads and writes on `Dispatchers.IO` |
| DI | Manual `AppContainer` |
| Local database | SQLite with `SQLiteOpenHelper`, `PRAGMA foreign_keys` on |
| Preferences | DataStore (appearance), SharedPreferences (session, home cards, scheduled alarms) |
| Localization | English (default) and Spanish via inline `tr(es, en)` (`core/I18n.kt`); language chosen per device; seed names in `Defaults` |
| Cloud | Firebase Auth + Cloud Firestore |
| Background | WorkManager: `SyncWorker` (immediate when online + periodic every 15 min) and `DailyWorker` (8:00) |
| Notifications | AlarmManager (exact if allowed, otherwise windowed) + `NotificationCompat`, Snooze 1 h / Done actions |
| Testing | JUnit (JVM), instrumented tests with real SQLite, Firebase Emulator for the rules |

### 3.3 Writes and observation

Every write goes through `Store.save` / `Store.softDelete` inside `Store.tx { }` (reentrant):

1. Stamps `created_at`, `updated_at`, `created_by` and increments `version`.
2. Writes the row.
3. If the session is a cloud session, puts the full row as JSON in `sync_outbox` (replacing the previous entry for the same entity).
4. Writes an entry in `activity_log` (also synced).
5. After the outer commit, announces which tables changed; screens observing them reload, the alarm scheduler refreshes if `reminder` changed, and a sync is requested.

### 3.4 SQLite ↔ Firestore sync

```mermaid
sequenceDiagram
  participant S as Store
  participant DB as SQLite
  participant E as SyncEngine
  participant FS as Firestore
  S->>DB: transaction: row + sync_outbox + activity_log
  S-->>E: SyncWorker.requestSoon (when online)
  E->>FS: WriteBatch (≤ 400 docs), server_updated_at = serverTimestamp
  E->>DB: deletes confirmed entries from the outbox
  E->>FS: per collection: server_updated_at > cursor − 5 s
  FS-->>E: changed documents (including deleted_at)
  E->>DB: UPDATE and, if missing, INSERT (never REPLACE: it would cascade-delete children); saves cursor in sync_state
```

- **Order:** collections are processed parents first, then children (`Schema.SYNCED`), and the pull uses `PRAGMA defer_foreign_keys`.
- **Conflicts:** if a row has pending changes in the outbox, the pull doesn't overwrite it; the later push wins.
- **When:** on save (when online), when returning to the app, every 15 minutes and with "Sync now" in Settings. There are no real-time listeners (saves reads).
- **Errors:** a failed batch increments `attempts` and stores `last_error`; Settings shows pending items and the last error.
- **Documents:** their data is synced; the file stays on the phone (`files/documents/`).

### 3.5 Authentication, household and migration

- **Cloud:** Firebase Auth (email and password, recovery). On sign-in: if the phone already has the household, it is used; otherwise it is looked up in `users/{uid}.default_household_id`; if it doesn't exist, it is created with its seed data and published in a single batch (`households/{hid}`, `members/{uid}`, `users/{uid}`).
- **Local:** existing PBKDF2 authentication; user key `local:<id>`.
- **v1 migration:** runs at sign-in (not in `onUpgrade`, because it needs the household). Local records: once per record (`records.migrated_entity`). v1 cloud records: once per account (`users/{uid}.legacy_migrated_at`). Mapping in [DATABASE.md](DATABASE.md) §5.
- The Firebase user ID no longer uses `uid.hashCode()` (it could collide); the text `uid` is used.

### 3.6 Notifications

- `POST_NOTIFICATIONS` is requested when opening tasks, reminders, events, laundry, waste or maintenance.
- Derived reminders (bill, task, waste, event, laundry, repair) are created and updated along with their source.
- Alarms are scheduled for the next 30 days; they are rescheduled after a phone reboot, after an app update, after syncing and every day at 8:00.
- `DailyWorker` also notifies about low-stock or expiring products, and on the 1st of each month announces that the previous month's report is ready.

### 3.7 Automations

| # | Trigger | Effect (same transaction) |
|---|---|---|
| A1 | Close a shopping list | Expense in "Groceries" for the actual total; purchased products are added to inventory; pending items move to a new list |
| A2 | Low stock | Button on the list: adds what's missing up to the minimum, without duplicates |
| A3 | Pay a bill | Expense linked to the bill and the due date; advances `next_due_on`; updates its reminder |
| A4 | Complete a recurring task | Creates the next occurrence and moves the reminder |
| A5 | Record an expense | Alert on reaching 80 % and 100 % of the category budget |
| A6 | Meal plan | Calculates missing ingredients against inventory and adds them to the list |
| A7 | Mark a meal as cooked | Deducts ingredients from inventory (earliest-expiring first) |
| A8 | Repair resolved with a cost / maintenance done | A single expense in "Maintenance" (updated if the cost changes) |
| A9 | 1st of the month | Monthly report notification; shared by email from Reports |

Automations find seed categories, accounts and lists through `Defaults` (e.g. `Defaults.GROCERIES.matches(name)`), so they work in either language.

## 4. Firebase

### 4.1 Firestore structure

```
users/{uid}                                  displayName, email, createdAt, default_household_id, legacy_migrated_at
users/{uid}/modules/{m}/records/{id}         v1 records (migration and generic modules)
households/{hid}                             id, name, currency, timezone, owner_uid, created_at
households/{hid}/members/{uid}               role, display_name, joined_at
households/{hid}/{collection}/{id}           same columns as the SQLite table (snake_case) + server_updated_at
```

Collections: `accounts`, `categories`, `bills`, `shoppingLists`, `transactions`, `budgets`, `savingsGoals`, `products`, `locations`, `inventoryItems`, `inventoryMovements`, `shoppingItems`, `tasks`, `reminders`, `recipes`, `recipeIngredients`, `mealPlan`, `events`, `laundryLoads`, `wasteSchedules`, `assets`, `repairs`, `maintenancePlans`, `documents`, `activity`.

### 4.2 Rules

They live in `firestore.rules` and are tested with `firebase-tests/` (25 cases on the emulator). In short:

- Only members can read or write a household and its collections.
- When creating a household, the creator must be `owner_uid` and create their `OWNER` membership in the same batch. Nobody else can join yet (invitations are phase 4).
- Each entity must carry `id` equal to the document, `household_id` equal to the household, `server_updated_at == request.time`, `version`, `created_at` (immutable) and `updated_at`.
- `delete` is forbidden except on v1 records; deletion is soft (`deleted_at`).
- `users/{uid}` only accepts its known fields, and `default_household_id` must be one of the user's households.

### 4.3 Services

| Service | Use | Status |
|---|---|---|
| Auth | Email and password, recovery | Implemented |
| Firestore | Cloud copy and sync | Implemented; tested with the rules emulator, still needs testing against the real project |
| Storage | Document files | Not implemented (files stay on the phone) |
| Cloud Functions | Automatic report by email | Not implemented (requires Blaze) |
| FCM | Notifications between members | Phase 4 |

## 5. Future-proofing

- **Multiple members:** `household_member`, `created_by` and `actor_key` in the history already exist; invitations and their rules are missing.
- **Stores (D1/Ara) and prices:** `shopping_item` stores estimated and actual price per product (`ShoppingService.lastPrice`); `store` and `price_observation` are missing.
- **Prediction:** `inventory_movement` and `fin_transaction` are complete histories.
- **iOS:** can use the same Firestore structure and the same rules.
