# APIs and services

The app does not call any HTTP APIs of its own or from third parties. It uses:

- **Firebase Authentication** (email and password) and **Cloud Firestore** through the Android SDK, only if `app/google-services.json` exists. Structure and rules in [ARCHITECTURE.md](ARCHITECTURE.md) §4.
- Android system APIs: AlarmManager, WorkManager, notifications, document picker (`ACTION_OPEN_DOCUMENT`), `FileProvider` and `ACTION_SEND` to share reports.

Planned integrations (phase 4): D1/Ara prices (from Cloud Functions, so keys are not exposed), FCM.
