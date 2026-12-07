# Security and privacy

- **Local accounts:** PBKDF2-HMAC-SHA256 with a random salt (120,000 iterations); constant-time comparison.
- **Cloud accounts:** Firebase Authentication manages credentials; the app does not store passwords.
- **Isolation:** all data belongs to a household (`household_id`) and every local query filters by it. In Firestore, `firestore.rules` only lets household members read and write, requires the server timestamp and forbids hard deletes. The rules are tested with `firebase-tests/`.
- **No secrets in the APK:** `google-services.json` only contains client identifiers and is excluded from Git. No service account or private API key is used.
- **Documents:** files are copied to the app's private storage (`files/documents/`) and opened through a `FileProvider` with a temporary read grant. They are not uploaded to the cloud.
- **Limitations:** the SQLite database is not encrypted beyond Android's own encryption; someone with root access could read it. Local mode has no password recovery. Android backup is disabled (`allowBackup=false`), so uninstalling the app deletes any local data that hasn't been synced.
