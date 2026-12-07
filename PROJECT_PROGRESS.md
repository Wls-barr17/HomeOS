# HomeOS Progress

## 2026-12-06 — Bilingual UI (2.2.0)

The app is now in English by default, with a language selector (English / Español) in Settings and on the sign-in screen. Screens use inline `tr(es, en)`; the seed records described in `Defaults` are matched in either language and renamed when the language changes; dates follow the chosen language. Documentation translated to English.

## 2026-12-06 — HomeOS implemented (phases 0–3)

The product defined in `docs/REQUIREMENTS.md` was implemented on SQLite (`SQLiteOpenHelper`) + Firebase:

- **Data:** SQLite schema v2 with 29 typed tables per household (`data/db/Schema.kt`), `Store` as the only write path (outbox + history + UI notifications), migration of v1 records at sign-in.
- **Sync:** `SyncEngine` (batched push with server timestamp, incremental pull, last write wins), `SyncWorker` and `DailyWorker`. New per-household `firestore.rules` and `firebase.json`.
- **Modules:** dashboard, finances, shopping, inventory, tasks, reminders, meals and recipes, calendar, laundry, waste, maintenance, documents, reports, history and settings. Habits, goals and avoided expenses still use the generic form.
- **Automations A1–A9** and reminders with AlarmManager (Snooze / Done actions, rescheduling after reboot).
- **Verified:** `assembleDebug` succeeds; 13 JVM tests, 9 instrumented tests (emulator API 37) and 25 Firestore rules tests (emulator) pass; walkthrough of every screen on the emulator with no crashes.

Pending: connect the real Firebase project, move a local household to the cloud when Firebase is configured, CI, Cloud Storage and automatic report delivery (require Blaze), phase 4. Details in `docs/ROADMAP.md`.

---

## Earlier history (v1 prototype)

Updated: 2026-11-13

## Current architecture

The project has been redirected from Flutter to Android-native Kotlin as requested. Root Gradle settings allow Android Studio to open the repository root. The app uses Jetpack Compose Material 3 and supports local SQLite or Firebase Authentication/Cloud Firestore when the owner supplies `app/google-services.json` and publishes the provided rules. Firebase SDK initialization is skipped when the configuration is absent.

## Implemented

- Local registration and login with email/name validation, PBKDF2-HMAC-SHA256 + random salt, duplicate-email rejection, persistent session, and sign-out.
- SQLite users and user-scoped records; database work from the controller runs on a single background executor.
- Responsive adaptive Compose module grid, now grouped into Finance, Home, and Daily Life sections.
- GitHub-inspired HomeOS design tokens with animated accent transitions and dark, light, and system modes.
- Four selectable accent palettes (green, blue, red, yellow) and an Appearance screen for account identity and appearance preferences.
- Theme and accent preferences persisted with Android Preferences DataStore.
- Optional Firebase integration: Firebase email/password registration and sign-in, account profile creation, password reset request, user/module-scoped Firestore CRUD, finance totals, friendly Spanish auth/network errors, and sign-out. Existing local SQLite authentication remains the fallback before cloud configuration is added.
- Firestore owner-only security rules in `firestore.rules`; local Firebase configuration file is excluded from Git.
- CRUD forms for finance, budgets, savings, avoided expenses, categories, reports, laundry, groceries, home shopping, inventory, pantry, maintenance, tasks, habits, subscriptions, payments, calendar, reminders, and goals.
- Finance dashboard totals stored/calculated in integer COP minor units.
- Unit tests for password hashing and an Android instrumentation test covering registration/login, all module CRUD storage, finance totals, and separation between accounts.
- `:app:assembleDebug` succeeded after cleanup; `:app:testDebugUnitTest` passed 2 tests; `:app:connectedDebugAndroidTest` passed 1 integration test on `emulator-5554` (Medium_Phone API 37).
- On 2026-11-13, `:app:assembleDebug` succeeded after the design system changes and `:app:testDebugUnitTest` succeeded. `:app:connectedDebugAndroidTest` was attempted but could not run because the only detected emulator (`emulator-5562`) was offline. Rerun once an Android device is online.
- On 2026-11-13, Firebase dependencies and integration code compiled successfully with `:app:assembleDebug`, and `:app:testDebugUnitTest` passed. Cloud registration, reads, and writes cannot be verified until the owner's Firebase app configuration and Firestore rules are installed.
- Earlier APK installed and launched on `emulator-5554`; no fatal Android runtime error appeared in that launch log. Current debug artifact: `app/build/outputs/apk/debug/app-debug.apk` (25,477,110 bytes, rebuilt 2026-11-13).
- Replaced Flutter/Firebase setup documentation with Kotlin/local-storage instructions.
- Removed Flutter source, Gradle subproject, Firebase rules/configuration, Dart manifests/tests, and Flutter-generated outputs. Root `local.properties` now contains only the Android SDK path.

## Important scope decisions and remaining work

- Without the owner's Firebase configuration, profiles and records are local only. Firebase email/password auth, reset request, and Firestore are implemented, but not yet connected to a real owner project or cloud-verified. Email verification is still pending.
- Modules use one shared generic record form. Domain-specific features such as recurring schedules, inventory quantity controls, calendar views, automated financial links, PDF reports, and reminders still need dedicated implementation.
- SQLite content is not encrypted at rest; only passwords are hashed. This is a local-first implementation, not a production server identity system.
- The CUA visual review of the emulator timed out, so screen-by-screen visual inspection was not completed. APK installation and launch were independently verified with ADB.
- Release signing/AAB and accessibility/widget tests remain pending.

## Next steps

1. Connect and verify against the owner's Firebase project using the steps in `docs/INTEGRATIONS_SETUP.md`, then implement email verification/password recovery.
2. Implement domain-specific module workflows, reports/charts, calendar, reminders, exports, and notification scheduling instead of treating every module as generic records.
3. Integrate the external APIs described in the master requirements after the backend and required credentials/configuration are provided; then add Compose UI tests and repeat connected tests on an online emulator.
4. Prepare release signing and Android App Bundle after distribution credentials are configured.

## Latest phase: visual foundation

The theme screen and DataStore persistence are implemented. Firebase Auth/Firestore code and owner-only rules have been added and compile in a debug build. The dashboard uses domain group headings. Cloud service behavior remains unverified until a real Firebase project is configured; external APIs and the complete product are still pending.

## Cleanup limitation

The project no longer references Flutter, but Windows denied deletion of `.tooling/flutter/bin/cache/dart-sdk/bin/dart.exe` despite a retry outside the sandbox. I did not change file ACLs or Windows security settings to force removal. Other Flutter source, manifests, caches, and downloaded archives were removed. The remaining ignored SDK directory is unused by Gradle and the Kotlin app and can be deleted manually if desired.
