# Build and distribution

- Debug: `.\gradlew.bat :app:assembleDebug` → `app/build/outputs/apk/debug/app-debug.apk`.
- Firestore rules: `firebase deploy --only firestore:rules` from the root (uses `firebase.json`), or paste `firestore.rules` into the console.

Before publishing on the Play Store: settle the final name and `applicationId` (they can't be changed later), create the signing key outside the repository, build the signed AAB, complete the privacy policy and the data safety section, and test sync against the real Firebase project.
