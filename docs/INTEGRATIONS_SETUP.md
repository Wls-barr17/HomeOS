# HomeOS: connecting Firebase and external services

## Connect your Firebase project to HomeOS

The app already includes Firebase Authentication (email/password), Cloud Firestore, the Google Services Android plugin and UID-based access rules. Follow these steps to link your project:

1. Open [Firebase Console](https://console.firebase.google.com/) and sign in with your Google account. Create a project or open the existing project you want to use for HomeOS.
2. In the project overview, click **Add app** and choose **Android**.
3. In **Android package name**, enter exactly `com.homeos.homeos`. You can confirm it in `app/build.gradle.kts`, in the `applicationId` field. The nickname is optional; you don't need SHA-1 for email and password.
4. Register the app and download `google-services.json`.
5. Copy that file, without renaming it, to this path on your computer: `C:\Users\wilso\Downloads\HomeOS\app\google-services.json`. Don't put it in the root folder. The file is excluded from Git.
6. In Firebase Console go to **Authentication → Get started → Sign-in method → Email/Password**, enable it and save.
7. Go to **Firestore Database → Create database**. Choose production mode and a location suitable for your users. The service location is hard to change later.
8. In the Firestore **Rules** tab, replace the initial rules with the full contents of this project's `firestore.rules` file and click **Publish**. Without this, reads and writes should stay blocked.
9. Go back to Android Studio, open the `HomeOS` root, click **Sync Project with Gradle Files** and then run `app` with your phone or emulator connected to the internet.
10. Once you have copied the file and published the rules, tell me: **“Firebase ready”**. You don't need to paste the file contents here. I'll check the project/package name, build with Google Services enabled and run the sign-up/sign-in and sync flow on the device.

The JSON file contains Firebase client configuration identifiers, not a service account key. Even so, keep it in the local project: HomeOS ignores it in Git. Never download or share a **service account** JSON key; it must not be included in an Android app.

### What will be tested with the real project

- Sign-up and sign-in with Firebase Authentication, and password reset.
- Creating the household in the cloud: `households/{hid}`, `members/{uid}` and `users/{uid}` in a single batch.
- Sync: a change made offline is uploaded when the network returns; reinstalling the app (or signing in from another phone) restores the whole household.
- One-time migration of the v1 records in `users/{uid}/modules/...`.
- Rules: a user can't read or write a household they are not a member of (already tested with the emulator in `firebase-tests/`).

The rules can also be published with `firebase deploy --only firestore:rules` from the project root (uses `firebase.json`).

When `google-services.json` doesn't exist, the app uses local mode. **Important:** once Firebase is configured, sign-in happens only through Firebase and the local accounts on that phone can no longer sign in; their data stays in the phone's database, but it **is not yet moved to the cloud automatically** (pending, see ROADMAP). If you already have important data in local mode, let me know before copying `google-services.json`.

## Other services from the master prompt

- **Gemini:** don't send me an API key through the chat. For production, the key must live in a backend/Cloud Functions or an authenticated proxy; a key embedded in an APK can be extracted. When we implement the AI module, we'll agree on the project/provider and the secure way to create the secret.
- **Resend:** needs a secure backend, `RESEND_API_KEY` as a server secret and a verified sender domain. That key can't be stored in the Android client.
- **Open Food Facts:** public API; HomeOS can integrate it without a secret key.
- **Frankfurter:** public exchange-rate API; HomeOS can integrate it without a secret key.
- **ML Kit:** on-device scanning/processing, no personal API key.
- **Local notifications and PDF:** no API keys required; implemented with Android APIs and permissions when we get to those modules.

Don't share Google passwords, service accounts, private tokens or signing passwords. If an integration requires a secret from the owner, I'll ask for its exact name and where to store it locally or in the backend at that phase.

## Release preparation

To produce a signed AAB, the owner will create a distribution keystore. Its path and passwords will be stored in a local file ignored by Git. The keystore isn't needed to run a debug build on the phone.
