# Installation and development

1. Install Android Studio, the Android SDK, an emulator image and a compatible JDK (the bundled JBR is recommended).
2. Open the project's root folder, where `settings.gradle.kts` and `app/` are. Don't open the root as a Flutter project or use `gradle init`.
3. Accept the SDK licenses from Android Studio (SDK Manager) if prompted.
4. Start an emulator from **Tools → Device Manager** and press **Run** on the Android `app` configuration.

In PowerShell you can build with `.\gradlew.bat :app:assembleDebug`. The main code is in `app/src/main/java/com/homeos/homeos`.
