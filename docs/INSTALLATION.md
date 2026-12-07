# Instalación y desarrollo

1. Instala Android Studio, Android SDK, una imagen de emulador y un JDK compatible (se recomienda el JBR incluido).
2. Abre la carpeta raíz del proyecto, donde están `settings.gradle.kts` y `app/`. No abras la raíz como proyecto Flutter ni uses `gradle init`.
3. Acepta las licencias del SDK desde Android Studio (SDK Manager) si se solicita.
4. Inicia un emulador desde **Tools → Device Manager** y pulsa **Run** en la configuración Android `app`.

En PowerShell se puede compilar con `.\gradlew.bat :app:assembleDebug`. El código principal está en `app/src/main/java/com/homeos/homeos`.
