# Changelog

## 2.2.0 (2026-12-06)

- The app is now in **English by default**, with a language selector (**English / Español**) in Settings and on the sign-in screen.
- The default categories, accounts, storage locations and lists the app created are renamed to the chosen language. Records you named yourself are not changed.
- Dates follow the chosen language (e.g. "Dec 6, 2026" / "6 dic 2026").
- Documentation translated to English.

## 2.1.0 (2026-12-06)

- The app is now named **HomeOS**.
- Household currency selector in Settings: **COP** (`$ 1.000.000`) or **USD** (`US$ 1,000.00`). It syncs with Firestore; the rules only accept COP or USD.
- Household name and currency edited offline are no longer lost on the next sync.
- Long totals shrink to fit on one line.

## 2.0.0 — HomeOS (2026-12-06)

- SQLite schema v2 with typed tables per module, all organized by household; automatic migration of v1 records.
- Custom SQLite ↔ Firestore sync (outbox, incremental pull, last write wins) and new per-household Firestore rules with tests.
- Modules: Dashboard, Finances (accounts, categories, transactions, budgets, bills, goals), Shopping, Inventory, Tasks, Reminders, Meals and recipes, Calendar, Laundry, Waste, Maintenance, Documents, Reports, History and Settings.
- Automations A1–A9 across modules.
- Reminders with AlarmManager and notification actions; daily jobs with WorkManager.
- Unit, on-device integration and Firestore rules tests.

## 1.0.0-kotlin

- Native Android rebuild with Kotlin and Jetpack Compose Material 3.
- Local sign-in/registration with PBKDF2 and a persistent session.
- Local SQLite, module CRUD, finance dashboard and unit/instrumented tests.
