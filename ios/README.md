# HomeOS for iOS

SwiftUI app (iOS 17+) with the same features and look as the Android app, built on `HomeOSKit`
(models, SQLite schema shared with Android, services) and Firebase (optional cloud sync).

```
ios/
  project.yml          XcodeGen spec (the .xcodeproj is generated, not committed)
  HomeOS/
    App/               @main app, AppModel, routes, auth screen, tab shell, More grid
    Theme/             palette (dark/light/system, 4 accents), motion tokens
    Components/        ScreenScaffold, HomeCard, StatValue, ProgressBar, chips, rows, form fields, toasts…
    Screens/           one file per module screen
    Resources/         asset catalog (app icon, accent), InfoPlist.strings (en/es)
    Info.plist
  HomeOSUITests/       launch smoke tests (screenshots attached to the .xcresult)
  HomeOSKit/           Swift package: core logic + `swift test`
```

## Build and run (Mac with Xcode 16)

```sh
brew install xcodegen
cd ios
xcodegen generate
open HomeOS.xcodeproj        # pick an iPhone simulator and press Run
```

From the command line:

```sh
cd ios
xcodegen generate
xcodebuild -project HomeOS.xcodeproj -scheme HomeOS \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=latest' \
  -clonedSourcePackagesDirPath .spm CODE_SIGNING_ALLOWED=NO build test
```

Core tests only: `cd ios/HomeOSKit && swift test`.

The app works in **local mode** out of the box (account and data stay on the device).
For cloud mode, put your `GoogleService-Info.plist` (Firebase console → iOS app with bundle id
`com.homeos.homeos`) in `ios/HomeOS/Resources/`. It is git-ignored; Firebase is configured only when it is present.

## CI (GitHub Actions)

`.github/workflows/ios.yml` runs on pushes to `main`, `feature/ios` and `feature/ios-*` that touch `ios/`:

| Job | What it does |
| --- | --- |
| `kit` | `swift test` in `ios/HomeOSKit` |
| `app` | XcodeGen → build the app and run the UI smoke tests on an iPhone 16 simulator. Artifacts: `ios-app-results` (log + `.xcresult`) and `ios-screenshots` (PNG screenshots from the UI tests) |
| `testflight` | Only on a manual run (**Actions → iOS → Run workflow**) and only when the App Store Connect secrets exist; otherwise it is skipped with a notice |

No Mac is needed: every build runs on GitHub's macOS runners.

## Enabling TestFlight

You need a paid [Apple Developer Program](https://developer.apple.com/programs/) membership.

1. **Create the app record.** In [App Store Connect](https://appstoreconnect.apple.com) → *Apps* → **+** → *New App*:
   platform iOS, name "HomeOS" (or any available name), primary language, bundle ID **`com.homeos.homeos`**
   (if it is not in the list, register it first in *Certificates, Identifiers & Profiles → Identifiers → +
   App IDs*), SKU e.g. `homeos-ios`.
2. **Create an API key.** App Store Connect → *Users and Access* → *Integrations* → *App Store Connect API* →
   *Team Keys* → **+**. Name it "GitHub CI", access **App Manager** (Admin also works). Download the `.p8`
   file (only downloadable once) and note the **Key ID** and the **Issuer ID** shown above the table.
3. **Find your Team ID.** [developer.apple.com/account](https://developer.apple.com/account) → *Membership details* → *Team ID* (10 characters).
4. **Add 4 repository secrets.** GitHub → repo → *Settings* → *Secrets and variables* → *Actions* → *New repository secret*:

   | Secret | Value |
   | --- | --- |
   | `APP_STORE_CONNECT_API_KEY_ID` | Key ID, e.g. `ABC123DEFG` |
   | `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID (UUID) |
   | `APP_STORE_CONNECT_API_KEY_P8` | Full contents of the `.p8` file, including the `-----BEGIN PRIVATE KEY-----` lines |
   | `APPLE_TEAM_ID` | Team ID |

5. **Run the workflow.** GitHub → *Actions* → *iOS* → *Run workflow* → choose the branch. After `kit` and `app`
   pass, `testflight` archives a Release build with automatic signing (Xcode creates the certificate and
   provisioning profile through the API key) and uploads it. The build number is the workflow run number, so every
   upload is unique; the version is `MARKETING_VERSION` in `project.yml` (2.2.0).
6. **Test.** The build shows up in App Store Connect → *TestFlight* after processing (5–30 min). Answer the export
   compliance question once if asked (the app declares `ITSAppUsesNonExemptEncryption = NO`), add yourself under
   *Internal Testing*, and install it with the TestFlight app on your iPhone.

Secrets never live in the repo: the key is written to the runner's temp folder during the job and deleted afterwards.
