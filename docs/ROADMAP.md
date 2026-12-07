# HomeOS — Roadmap

Version 1.0 · 2026-12-06

## Status (2026-12-06)

| Phase | Status |
|---|---|
| 0 — Foundations | ✅ Done. The real Firebase project and CI on GitHub Actions still need to be connected. |
| 1 — MVP | ✅ Done: sign-in and household, sync, finances (accounts, categories, transactions, budgets, bills, goals), inventory, shopping, tasks, reminders, dashboard. Automations A1–A5 with tests. |
| 2 — Daily life | ✅ Done: meals and recipes (A6, A7), unified calendar, laundry, waste, savings goals, notification actions. |
| 3 — Home and analytics | ✅ Done on the phone: maintenance and repairs (A8), documents (local file), monthly reports (A9, shared by email), history, customizable dashboard. **Without** Cloud Storage or automatic email delivery (they need Blaze). |
| Languages | ✅ Done (2.2.0): English by default, Spanish selectable in Settings and on the sign-in screen; seed records renamed when the language changes; documentation in English. |
| 4 — Expansion | ⏳ Pending. |

## To finish phases 0–3

1. Copy `app/google-services.json`, publish `firestore.rules` and test sign-up, sync between two phones and reinstalling (steps in [INTEGRATIONS_SETUP.md](INTEGRATIONS_SETUP.md)).
2. Move a local household to the cloud: today, when Firebase is configured, local accounts can no longer sign in and their data isn't uploaded automatically.
3. CI: `:app:assembleDebug`, `:app:testDebugUnitTest` and `firebase-tests` on GitHub Actions.
4. If Blaze is enabled: upload document files to Cloud Storage and a Cloud Function that emails the monthly report.
5. Compose UI tests and an accessibility review (TalkBack, large font sizes).

## Phase 4 — Expansion

Multiple members with invitations (invitation document + rules), push with FCM, D1/Ara integration (`store`, `store_product`, `price_observation`), price comparison and history, shopping suggestions based on the budget, meal recommendations, inventory depletion prediction, iOS.

## Owner's pending decisions


| # | Question | Recommendation |
|---|---|---|
| P1 | ~~Replace the prototype?~~ Resolved: keep SQLite (`SQLiteOpenHelper`) + Firebase and evolve it. | — |
| P2 | ~~Product name.~~ Resolved: **HomeOS**, package `com.homeos.homeos`. | — |
| P3 | Enable the Firebase Blaze plan (pay-as-you-go with a free tier)? | Needed for Cloud Functions (automatic email reports) and for Storage in new projects. Can be decided in phase 3. |
| P4 | Which account sends the email reports? | SMTP with a Gmail app password through the *Trigger Email* extension: the simplest option. |
