# Testing

```powershell
.\gradlew.bat :app:testDebugUnitTest                 # JVM, no emulator
.\gradlew.bat :app:connectedDebugAndroidTest         # with an emulator or phone running
cd firebase-tests; npm install; npm test             # Firestore rules (requires Firebase CLI and Java 21+)
```

| Suite | What it covers |
|---|---|
| `app/src/test` · `RecurrenceTest`, `FormatsTest`, `PasswordHasherTest` | RRULE (intervals, weekdays, the 31st without drifting, February 29), COP money (`12.500`, `12500,50`, `$ 1.250.000`), quantities in thousandths, `d/M/yyyy` dates, PBKDF2 hash. |
| `app/src/androidTest` · `HomeIntegrationTest` | Real SQLite database: v1 → v2 migration without loss or duplicates; household with seed data; A1 (close shopping trip → expense + inventory), A2 (low stock → list without duplicates), A3 (pay bill → expense, due date on the 31st without drifting, reminder), A4 (recurring task), A5 (budget), A6/A7 (meals ↔ shopping ↔ inventory), A8 (repair → a single expense), calendar and report; outbox and soft delete in a cloud session. |
| `app/src/androidTest` · `LocalHomeRepositoryTest` | v1 API (local registration/login, generic records, isolation between accounts). |
| `firebase-tests/rules.test.mjs` | 25 `firestore.rules` cases on the emulator: household creation in one batch, no joining other households, required server timestamp, consistent `household_id`/`id`, immutable `created_at`, no hard deletes, profiles and v1 records. |

Instrumented tests use a uniquely named database and preferences and delete them when done; they don't touch the app's normal data.

Latest result (2026-12-06, Medium_Phone API 37 emulator): 13 JVM tests, 9 instrumented and 25 rules tests, all passing.
