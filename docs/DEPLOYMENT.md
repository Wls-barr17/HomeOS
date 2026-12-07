# Build y distribución

- Debug: `.\gradlew.bat :app:assembleDebug` → `app/build/outputs/apk/debug/app-debug.apk`.
- Reglas de Firestore: `firebase deploy --only firestore:rules` desde la raíz (usa `firebase.json`), o copiar `firestore.rules` en la consola.

Antes de publicar en Play Store: definir el nombre y el `applicationId` definitivos (no se pueden cambiar después), crear la clave de firma fuera del repositorio, generar el AAB firmado, completar la política de privacidad y la sección de seguridad de datos, y probar la sincronización contra el proyecto Firebase real.
