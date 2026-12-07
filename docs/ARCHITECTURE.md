# HomeOS — Arquitectura

Versión 1.0 · 2026-12-06 · Estado: implementada (fases 0–3)

Stack definido por el propietario: **SQLite local (`SQLiteOpenHelper`) + Firebase en la nube.** No se usan Room, Supabase ni un backend propio.

## 1. Vista general

```mermaid
flowchart LR
  subgraph Android
    UI[Compose UI · pantallas] --> VM[HomeViewModel · navegación y estado]
    VM --> SVC[Servicios por módulo · automatizaciones]
    SVC --> STORE[Store · única vía de escritura]
    STORE --> DB[(SQLite · HomeDatabase v2)]
    STORE --> OUTBOX[(sync_outbox)]
    STORE -->|aviso de tablas cambiadas| VM
    SYNC[SyncEngine · SyncWorker] --> OUTBOX
    ALARM[ReminderScheduler · AlarmManager] --> DB
    DAILY[DailyWorker · 8:00] --> SVC
  end
  SYNC -->|SDK Firebase| FS[(Cloud Firestore)]
  Android -->|login| AUTH[Firebase Auth]
```

Si `app/google-services.json` no existe, la app funciona en **modo local**: misma base SQLite, mismas pantallas, sin sincronizar (ni outbox).

## 2. Decisiones

| # | Decisión | Motivo |
|---|---|---|
| ADR-1 | **SQLite es la fuente de verdad.** La UI solo lee de SQLite; Firestore es la copia en la nube. | Offline completo y consultas relacionales (presupuestos, inventario, reportes). |
| ADR-2 | **`SQLiteOpenHelper`** con tablas tipadas por módulo (esquema v2). La tabla genérica `records` de v1 se conserva. | Decisión del propietario; las tablas tipadas permiten conectar módulos. |
| ADR-3 | **Mapeadores `Table<T>` + un `Store`** en vez de un DAO por tabla. Cada tabla es un objeto pequeño en `data/db/Tables.kt` (fila ↔ modelo). | Una sola vía de escritura garantiza que fila, outbox e historial se escriban juntos. |
| ADR-4 | **Reactividad sin Room:** `Store` emite los nombres de tablas tocadas después de cada commit; `store.observe(...)` / `vm.query(...)` reconsulta al recibir el aviso. | UI reactiva sin agregar Room. |
| ADR-5 | **IDs UUID en texto**, iguales al ID del documento en Firestore. | Crear registros offline sin choques. |
| ADR-6 | **Todo pertenece a un hogar** (`household_id`). `Store.list` siempre filtra por hogar y excluye borrados. | Varios miembros más adelante sin rediseñar. |
| ADR-7 | **Sincronización propia** (outbox → lotes; pull incremental por `server_updated_at`). Gana la última escritura. | Firestore no sincroniza SQLite por sí solo. |
| ADR-8 | **Automatizaciones en el teléfono**, dentro de la misma transacción SQLite. | Funcionan offline y sin servidor. |
| ADR-9 | **Sin Cloud Functions por ahora.** El reporte mensual se genera en el teléfono y se comparte por correo con el botón Compartir. | Evita el plan Blaze; el envío automático queda para cuando se active. |
| ADR-10 | **Recurrencias RRULE** (subconjunto: DAILY/WEEKLY/MONTHLY/YEARLY, INTERVAL, BYDAY, BYMONTHDAY). Las mensuales se fijan con `BYMONTHDAY` para que el 31 no se corra a 28. | Un formato para tareas, facturas, residuos, mantenimiento, eventos y recordatorios. |
| ADR-11 | **Unicidad en los servicios, no en índices UNIQUE** (nombre de producto, presupuesto por categoría/mes, pago por vencimiento). | Dos teléfonos offline podrían crear el mismo dato y el índice rompería la sincronización. |
| ADR-12 | **DI manual** con `AppContainer` (sin Hilt). | Pocas dependencias; suficiente para un solo módulo. |
| ADR-13 | **Seguridad en las reglas de Firestore:** solo miembros, sello de tiempo del servidor obligatorio, sin borrado físico. | Sin backend, las reglas son la barrera del servidor. |
| ADR-14 | **Moneda por hogar (COP o USD)** en `household.currency`; `Money.format` toma la moneda activa. Los valores siempre se guardan en unidades menores y cambiar de moneda no los convierte. | Un formato coherente en toda la app sin duplicar columnas de dinero. |

## 3. Aplicación Android

### 3.1 Paquetes (`app/src/main/java/com/homeos/homeos`)

```
HomeApp.kt            Application + AppContainer (DI manual) + DashboardPrefs
MainActivity.kt       Activity única; abre destinos desde notificaciones
core/                 Formats.kt (Money COP, Qty en milésimas, Dates zona America/Bogota, newId), Recurrence.kt, PasswordHasher.kt
domain/               Models.kt (modelos de todos los módulos), HomeModels.kt (v1), AppearanceSettings.kt
data/
  HomeDatabase.kt     crea/migra el esquema; API v1 (users, records) para el modo local y el formulario genérico
  db/                 Schema.kt (DDL v2), Tables.kt (mapeadores), Store.kt (escrituras, outbox, historial, observación)
  service/            Finance, Inventory, Shopping, Task, Meal, Reminder, Home (lavandería, residuos, eventos),
                      Maintenance, Document, Calendar, Dashboard, Report, Household (hogar, semilla, migración), Auth
  sync/               SyncEngine.kt (push/pull Firestore), Workers.kt (SyncWorker, DailyWorker)
  FirebaseHomeRepository.kt  Firebase Auth + registros v1 en la nube (solo para migración y módulos genéricos)
notifications/        Notifier (canales, acciones), ReminderScheduler (AlarmManager), receptores de alarma y arranque
presentation/
  HomeViewModel.kt    sesión, pila de navegación, mensajes, run/load en IO
  Queries.kt          vm.query(tablas…) { consulta } → State que se actualiza solo
  HomeOSApp.kt        raíz, barra inferior / riel lateral (≥ 600 dp), pantalla Más, acceso
  components/         componentes compartidos (tarjetas, filas, formularios, campos de dinero/fecha/hora/recurrencia)
  screens/            Dashboard, Finanzas, Compras, Inventario, Tareas/Recordatorios, Comidas/Recetas,
                      Hogar (calendario, lavandería, residuos, mantenimiento, documentos), Cuenta (reportes, historial, ajustes, registros v1)
```

### 3.2 Tecnologías

| Necesidad | Elección |
|---|---|
| UI | Jetpack Compose + Material 3; navegación propia con una pila en `HomeViewModel` |
| Estado | `ViewModel` + `StateFlow` / `State` de Compose |
| Concurrencia | Coroutines + Flow; lecturas y escrituras SQLite en `Dispatchers.IO` |
| DI | `AppContainer` manual |
| Base local | SQLite con `SQLiteOpenHelper`, `PRAGMA foreign_keys` activo |
| Preferencias | DataStore (apariencia), SharedPreferences (sesión, tarjetas del inicio, alarmas programadas) |
| Nube | Firebase Auth + Cloud Firestore |
| Segundo plano | WorkManager: `SyncWorker` (inmediato con red + periódico cada 15 min) y `DailyWorker` (8:00) |
| Notificaciones | AlarmManager (exactas si se permiten, si no con ventana) + `NotificationCompat`, acciones Posponer 1 h / Hecho |
| Pruebas | JUnit (JVM), pruebas instrumentadas con SQLite real, Firebase Emulator para las reglas |

### 3.3 Escritura y observación

Toda escritura pasa por `Store.save` / `Store.softDelete` dentro de `Store.tx { }` (reentrante):

1. Sella `created_at`, `updated_at`, `created_by` y aumenta `version`.
2. Escribe la fila.
3. Si la sesión es de nube, deja la fila completa como JSON en `sync_outbox` (reemplaza la entrada anterior de la misma entidad).
4. Escribe una entrada en `activity_log` (también sincronizada).
5. Después del commit externo avisa qué tablas cambiaron; las pantallas que las observan se recargan, el planificador de alarmas se refresca si cambió `reminder` y se pide una sincronización.

### 3.4 Sincronización SQLite ↔ Firestore

```mermaid
sequenceDiagram
  participant S as Store
  participant DB as SQLite
  participant E as SyncEngine
  participant FS as Firestore
  S->>DB: transacción: fila + sync_outbox + activity_log
  S-->>E: SyncWorker.requestSoon (con red)
  E->>FS: WriteBatch (≤ 400 docs), server_updated_at = serverTimestamp
  E->>DB: borra del outbox lo confirmado
  E->>FS: por colección: server_updated_at > cursor − 5 s
  FS-->>E: documentos cambiados (incluye deleted_at)
  E->>DB: UPDATE y, si no existe, INSERT (nunca REPLACE: borraría hijos en cascada); guarda cursor en sync_state
```

- **Orden:** las colecciones se procesan de padres a hijos (`Schema.SYNCED`) y el pull usa `PRAGMA defer_foreign_keys`.
- **Conflictos:** si una fila tiene cambios pendientes en el outbox, el pull no la sobrescribe; el push posterior gana.
- **Cuándo:** al guardar (con red), al volver a la app, cada 15 minutos y con "Sincronizar ahora" en Ajustes. No hay listeners en tiempo real (ahorra lecturas).
- **Errores:** el lote fallido suma `attempts` y guarda `last_error`; Ajustes muestra los pendientes y el último error.
- **Documentos:** se sincronizan sus datos; el archivo queda en el teléfono (`files/documents/`).

### 3.5 Autenticación, hogar y migración

- **Nube:** Firebase Auth (correo y contraseña, recuperación). Al entrar: si el teléfono ya tiene el hogar se usa; si no, se busca en `users/{uid}.default_household_id`; si no existe, se crea con sus datos semilla y se publica en un solo lote (`households/{hid}`, `members/{uid}`, `users/{uid}`).
- **Local:** autenticación PBKDF2 existente; clave de usuario `local:<id>`.
- **Migración v1:** se ejecuta al iniciar sesión (no en `onUpgrade`, porque necesita el hogar). Registros locales: una vez por registro (`records.migrated_entity`). Registros v1 de la nube: una vez por cuenta (`users/{uid}.legacy_migrated_at`). Mapeo en [DATABASE.md](DATABASE.md) §5.
- El ID del usuario de Firebase ya no usa `uid.hashCode()` (podía repetirse); se usa el `uid` en texto.

### 3.6 Notificaciones

- `POST_NOTIFICATIONS` se pide al abrir tareas, recordatorios, eventos, lavandería, residuos o mantenimiento.
- Los recordatorios derivados (factura, tarea, residuos, evento, lavandería, reparación) se crean y actualizan con su fuente.
- Se programan alarmas para los próximos 30 días; se reprograman al reiniciar el teléfono, al actualizar la app, después de sincronizar y cada día a las 8:00.
- `DailyWorker` además avisa de productos con bajo inventario o por vencer, y el día 1 de cada mes avisa que el reporte del mes anterior está listo.

### 3.7 Automatizaciones

| # | Disparador | Efecto (misma transacción) |
|---|---|---|
| A1 | Cerrar una lista de compras | Gasto en "Mercado" por el total real; productos comprados suman inventario; pendientes pasan a una lista nueva |
| A2 | Bajo inventario | Botón en la lista: agrega lo faltante hasta el mínimo, sin duplicar |
| A3 | Pagar una factura | Gasto ligado a la factura y al vencimiento; avanza `next_due_on`; actualiza su recordatorio |
| A4 | Completar una tarea recurrente | Crea la siguiente ocurrencia y mueve el recordatorio |
| A5 | Registrar un gasto | Aviso al llegar al 80 % y al 100 % del presupuesto de la categoría |
| A6 | Plan de comidas | Calcula ingredientes faltantes contra inventario y los agrega a la lista |
| A7 | Marcar comida como preparada | Descuenta ingredientes del inventario (primero lo que vence antes) |
| A8 | Reparación resuelta con costo / mantenimiento realizado | Un solo gasto en "Mantenimiento" (se actualiza si cambia el costo) |
| A9 | Día 1 del mes | Notificación del reporte mensual; se comparte por correo desde Reportes |

## 4. Firebase

### 4.1 Estructura de Firestore

```
users/{uid}                                  displayName, email, createdAt, default_household_id, legacy_migrated_at
users/{uid}/modules/{m}/records/{id}         registros v1 (migración y módulos genéricos)
households/{hid}                             id, name, currency, timezone, owner_uid, created_at
households/{hid}/members/{uid}               role, display_name, joined_at
households/{hid}/{coleccion}/{id}            mismas columnas que la tabla SQLite (snake_case) + server_updated_at
```

Colecciones: `accounts`, `categories`, `bills`, `shoppingLists`, `transactions`, `budgets`, `savingsGoals`, `products`, `locations`, `inventoryItems`, `inventoryMovements`, `shoppingItems`, `tasks`, `reminders`, `recipes`, `recipeIngredients`, `mealPlan`, `events`, `laundryLoads`, `wasteSchedules`, `assets`, `repairs`, `maintenancePlans`, `documents`, `activity`.

### 4.2 Reglas

Están en `firestore.rules` y se prueban con `firebase-tests/` (25 casos con el emulador). En resumen:

- Solo los miembros leen o escriben un hogar y sus colecciones.
- Al crear un hogar, el creador debe ser `owner_uid` y crear su membresía `OWNER` en el mismo lote. Nadie más puede unirse todavía (las invitaciones son de la fase 4).
- Cada entidad debe traer `id` igual al documento, `household_id` igual al hogar, `server_updated_at == request.time`, `version`, `created_at` (inmutable) y `updated_at`.
- `delete` está prohibido salvo en los registros v1; el borrado es lógico (`deleted_at`).
- `users/{uid}` solo admite sus campos conocidos, y `default_household_id` debe ser un hogar del usuario.

### 4.3 Servicios

| Servicio | Uso | Estado |
|---|---|---|
| Auth | Correo y contraseña, recuperación | Implementado |
| Firestore | Copia en la nube y sincronización | Implementado; probado con el emulador de reglas, falta probar contra el proyecto real |
| Storage | Archivos de documentos | No implementado (los archivos quedan en el teléfono) |
| Cloud Functions | Reporte por correo automático | No implementado (requiere Blaze) |
| FCM | Avisos entre miembros | Fase 4 |

## 5. Preparación para el futuro

- **Varios miembros:** `household_member`, `created_by` y `actor_key` en el historial ya existen; faltan invitaciones y reglas para ellas.
- **Tiendas (D1/Ara) y precios:** `shopping_item` guarda precio estimado y real por producto (`ShoppingService.lastPrice`); faltan `store` y `price_observation`.
- **Predicción:** `inventory_movement` y `fin_transaction` son historiales completos.
- **iOS:** puede usar la misma estructura de Firestore y las mismas reglas.
