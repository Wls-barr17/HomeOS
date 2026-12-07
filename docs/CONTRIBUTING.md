# Contribuir

- Kotlin idiomático y Compose. Comentarios solo para decisiones que no son obvias.
- Toda escritura pasa por `Store` (`save`, `softDelete`, `tx`). No escribas en SQLite directamente: te saltarías el outbox, el historial y los avisos a la UI.
- La lógica de negocio y las automatizaciones van en `data/service`, no en las pantallas.
- Dinero en `Long` de unidades menores, cantidades en milésimas, fechas de calendario como `YYYY-MM-DD`.
- Una tabla nueva sincronizable necesita: DDL en `Schema.CREATE`, entrada en `Schema.SYNCED` (en orden padre → hijo), mapeador en `Tables.kt` y, si hace falta, ajuste en `firestore.rules` y su prueba.
- Antes de entregar: `:app:testDebugUnitTest`, `:app:connectedDebugAndroidTest` con emulador y, si cambian las reglas, `npm test` en `firebase-tests`.
