# Pruebas

```powershell
.\gradlew.bat :app:testDebugUnitTest                 # JVM, sin emulador
.\gradlew.bat :app:connectedDebugAndroidTest         # con un emulador o teléfono encendido
cd firebase-tests; npm install; npm test             # reglas de Firestore (requiere Firebase CLI y Java 21+)
```

| Conjunto | Qué cubre |
|---|---|
| `app/src/test` · `RecurrenceTest`, `FormatsTest`, `PasswordHasherTest` | RRULE (intervalos, días de la semana, día 31 sin corrimiento, 29 de febrero), dinero COP (`12.500`, `12500,50`, `$ 1.250.000`), cantidades en milésimas, fechas `d/M/yyyy`, hash PBKDF2. |
| `app/src/androidTest` · `HomeIntegrationTest` | Base SQLite real: migración v1 → v2 sin pérdida ni duplicados; hogar con datos semilla; A1 (cerrar compra → gasto + inventario), A2 (bajo inventario → lista sin duplicar), A3 (pagar factura → gasto, vencimiento del 31 sin corrimiento, recordatorio), A4 (tarea recurrente), A5 (presupuesto), A6/A7 (comidas ↔ compras ↔ inventario), A8 (reparación → un solo gasto), calendario y reporte; outbox y borrado lógico en sesión de nube. |
| `app/src/androidTest` · `LocalHomeRepositoryTest` | API v1 (registro/login local, registros genéricos, aislamiento entre cuentas). |
| `firebase-tests/rules.test.mjs` | 25 casos de `firestore.rules` en el emulador: creación del hogar en un lote, no unirse a hogares ajenos, sello de tiempo del servidor obligatorio, `household_id`/`id` coherentes, `created_at` inmutable, sin borrado físico, perfiles y registros v1. |

Las pruebas instrumentadas usan una base y preferencias con nombre único y las borran al terminar; no tocan los datos normales de la app.

Resultado más reciente (2026-12-06, emulador Medium_Phone API 37): 13 pruebas JVM, 9 instrumentadas y 25 de reglas, todas aprobadas.
