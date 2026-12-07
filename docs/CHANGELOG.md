# Cambios

## 2.1.0 (2026-12-06)

- El nombre de la app es **HomeOS**.
- Selector de moneda del hogar en Ajustes: **COP** (`$ 1.000.000`) o **USD** (`US$ 1,000.00`). Se sincroniza con Firestore; las reglas solo aceptan COP o USD.
- El nombre y la moneda del hogar editados sin conexión ya no se pierden en la siguiente sincronización.
- Los totales largos se ajustan a una línea.

## 2.0.0 — HomeOS (2026-12-06)

- Esquema SQLite v2 con tablas tipadas por módulo, todo organizado por hogar; migración automática de los registros v1.
- Sincronización propia SQLite ↔ Firestore (outbox, pull incremental, última escritura gana) y nuevas reglas de Firestore por hogar con pruebas.
- Módulos: Dashboard, Finanzas (cuentas, categorías, movimientos, presupuestos, facturas, metas), Compras, Inventario, Tareas, Recordatorios, Comidas y recetas, Calendario, Lavandería, Residuos, Mantenimiento, Documentos, Reportes, Historial y Ajustes.
- Automatizaciones A1–A9 entre módulos.
- Recordatorios con AlarmManager y acciones en la notificación; tareas diarias con WorkManager.
- Pruebas unitarias, de integración en dispositivo y de reglas de Firestore.

## 1.0.0-kotlin

- Reconstrucción Android nativa con Kotlin y Jetpack Compose Material 3.
- Inicio de sesión/registro locales con PBKDF2 y sesión persistente.
- SQLite local, CRUD de módulos, dashboard financiero y pruebas unitarias/instrumentadas.
