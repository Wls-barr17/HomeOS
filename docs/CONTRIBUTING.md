# Contributing

- Idiomatic Kotlin and Compose. Comments only for decisions that aren't obvious.
- Every write goes through `Store` (`save`, `softDelete`, `tx`). Don't write to SQLite directly: you would skip the outbox, the history and the UI notifications.
- Business logic and automations belong in `data/service`, not in screens.
- Money as `Long` minor units, quantities in thousandths, calendar dates as `YYYY-MM-DD`.
- User-facing text goes through `tr(es, en)` with both languages side by side. Seed records are declared in `Defaults` and looked up with `Defaults.X.matches(...)`, never by a literal name.
- A new syncable table needs: DDL in `Schema.CREATE`, an entry in `Schema.SYNCED` (in parent → child order), a mapper in `Tables.kt` and, if needed, a change in `firestore.rules` with its test.
- Before submitting: `:app:testDebugUnitTest`, `:app:connectedDebugAndroidTest` with an emulator and, if the rules change, `npm test` in `firebase-tests`.
