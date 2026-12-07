# Home Management — Hoja de ruta

Versión 1.0 · 2026-12-06

## Estado (2026-12-06)

| Fase | Estado |
|---|---|
| 0 — Fundaciones | ✅ Hecha. Falta conectar el proyecto Firebase real y la CI en GitHub Actions. |
| 1 — MVP | ✅ Hecha: acceso y hogar, sincronización, finanzas (cuentas, categorías, movimientos, presupuestos, facturas, metas), inventario, compras, tareas, recordatorios, dashboard. Automatizaciones A1–A5 con pruebas. |
| 2 — Vida diaria | ✅ Hecha: comidas y recetas (A6, A7), calendario unificado, lavandería, residuos, metas de ahorro, acciones en la notificación. |
| 3 — Hogar y análisis | ✅ Hecha en el teléfono: mantenimiento y reparaciones (A8), documentos (archivo local), reportes mensuales (A9, se comparten por correo), historial, dashboard personalizable. **Sin** Cloud Storage ni envío automático por correo (necesitan Blaze). |
| 4 — Expansión | ⏳ Pendiente. |

## Para terminar las fases 0–3

1. Copiar `app/google-services.json`, publicar `firestore.rules` y probar registro, sincronización entre dos teléfonos y reinstalación (pasos en [INTEGRATIONS_SETUP.md](INTEGRATIONS_SETUP.md)).
2. Pasar un hogar local a la nube: hoy, al configurar Firebase, las cuentas locales dejan de poder entrar y sus datos no se suben solos.
3. CI: `:app:assembleDebug`, `:app:testDebugUnitTest` y `firebase-tests` en GitHub Actions.
4. Si se activa Blaze: subir archivos de documentos a Cloud Storage y una Cloud Function que envíe el reporte mensual por correo.
5. Pruebas de UI con Compose y revisión de accesibilidad (TalkBack, tamaños de letra grandes).

## Fase 4 — Expansión

Varios miembros con invitaciones (documento de invitación + reglas), push con FCM, integración con D1/Ara (`store`, `store_product`, `price_observation`), comparación e historial de precios, sugerencias de compra según presupuesto, recomendaciones de comidas, predicción de agotamiento del inventario, iOS.

## Decisiones pendientes del propietario


| # | Pregunta | Recomendación |
|---|---|---|
| P1 | ~~¿Reemplazar el prototipo?~~ Resuelto: se mantiene SQLite (`SQLiteOpenHelper`) + Firebase y se evoluciona. | — |
| P2 | Nombre del producto y del paquete: "Home Management" con `com.homeos.homeos`, o un nombre nuevo. | Decidirlo antes de publicar en Play Store, porque el `applicationId` no se puede cambiar después. |
| P3 | ¿Se activa el plan Blaze de Firebase (pago por uso con cuota gratuita)? | Hace falta para Cloud Functions (reportes automáticos por correo) y para Storage en proyectos nuevos. Se puede decidir en la fase 3. |
| P4 | ¿Con qué cuenta se envían los reportes por correo? | SMTP con contraseña de aplicación de Gmail mediante la extensión *Trigger Email*: es lo más simple. |
