# Home Management

Aplicación Android nativa para administrar el hogar: finanzas, compras, inventario, comidas, tareas, recordatorios, lavandería, residuos, mantenimiento, documentos y reportes, conectados entre sí. Funciona sin conexión (SQLite) y se sincroniza con Firebase cuando se configura.

Kotlin · Jetpack Compose Material 3 · SQLite (`SQLiteOpenHelper`) · Firebase Auth + Cloud Firestore · WorkManager · AlarmManager. Español, pesos colombianos (COP), tema oscuro negro/blanco/verde.

## Abrir y ejecutar

1. En Android Studio, **Open** → carpeta raíz `HomeOS` (donde están `settings.gradle.kts` y `app/`). Usa el JBR incluido si pregunta por el JDK.
2. Elige un emulador o teléfono y pulsa **Run** sobre `app`.

```powershell
.\gradlew.bat :app:assembleDebug     # APK en app/build/outputs/apk/debug/app-debug.apk
```

Sin `app/google-services.json` la app trabaja en **modo local**. Para conectar Firebase sigue [docs/INTEGRATIONS_SETUP.md](docs/INTEGRATIONS_SETUP.md).

## Qué hace

| Módulo | Funciones |
|---|---|
| Inicio | Balance del mes, acciones rápidas, alertas, próximos 7 días, presupuestos y cuentas; tarjetas configurables |
| Finanzas | Movimientos (ingreso, gasto, transferencia), presupuestos por categoría, facturas recurrentes con pago, cuentas, metas de ahorro, categorías |
| Compras | Listas con prioridad y precios; cerrar la compra registra el gasto y suma al inventario |
| Inventario | Existencias por ubicación, mínimos, vencimientos, movimientos |
| Comidas | Plan semanal, recetas e ingredientes, faltantes a la lista, descontar al cocinar |
| Tareas y recordatorios | Prioridad, fecha, hora, repetición; notificaciones con Posponer / Hecho |
| Calendario | Todo lo programado de todos los módulos + eventos propios |
| Lavandería · Residuos · Mantenimiento | Lavadas y ciclos; horarios de recolección; reparaciones, preventivo, activos y garantías |
| Documentos | Facturas, garantías y contratos (PDF o imagen) con aviso de vencimiento |
| Reportes · Historial | Reporte mensual para compartir por correo; registro de cada cambio y automatización |

Automatizaciones entre módulos (compra → gasto + inventario, bajo inventario → lista, pagar factura → gasto, tarea recurrente → siguiente, alertas de presupuesto, comidas → lista / inventario, reparación → gasto, reporte mensual): ver [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) §3.7.

## Documentación

- [Requisitos](docs/REQUIREMENTS.md) · [Arquitectura](docs/ARCHITECTURE.md) · [Modelo de datos](docs/DATABASE.md) · [Hoja de ruta](docs/ROADMAP.md)
- [Guía de uso](docs/USER_GUIDE.md) · [Pruebas](docs/TESTING.md) · [Seguridad](docs/SECURITY.md) · [Firebase](docs/INTEGRATIONS_SETUP.md)

## Pruebas

```powershell
.\gradlew.bat :app:testDebugUnitTest :app:connectedDebugAndroidTest
cd firebase-tests; npm install; npm test
```

## Límites actuales

- Falta probar la sincronización contra el proyecto Firebase real (las reglas sí están probadas con el emulador).
- Al configurar Firebase, las cuentas locales existentes no se pasan solas a la nube.
- Los archivos de documentos se quedan en el teléfono (sin Cloud Storage) y el reporte mensual se comparte a mano (sin envío automático por correo).
- Un solo miembro por hogar; invitaciones, precios de tiendas (D1/Ara), predicciones e iOS son de la fase 4.
