# APIs y servicios

La app no llama a APIs HTTP propias ni de terceros. Usa:

- **Firebase Authentication** (correo y contraseña) y **Cloud Firestore** a través del SDK de Android, solo si existe `app/google-services.json`. Estructura y reglas en [ARCHITECTURE.md](ARCHITECTURE.md) §4.
- APIs del sistema Android: AlarmManager, WorkManager, notificaciones, selector de documentos (`ACTION_OPEN_DOCUMENT`), `FileProvider` y `ACTION_SEND` para compartir reportes.

Integraciones previstas (fase 4): precios de D1/Ara (desde Cloud Functions, para no exponer claves), FCM.
