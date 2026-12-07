# Home Management — Requisitos

Versión 1.0 · 2026-12-06 · Estado: base de la implementación (ver estado por fase en ROADMAP.md)

Principio: **centralizar, organizar, automatizar y analizar la administración del hogar.**

Documentos relacionados: [ARCHITECTURE.md](ARCHITECTURE.md) · [DATABASE.md](DATABASE.md) · [ROADMAP.md](ROADMAP.md)

---

## 1. Alcance y supuestos

- Plataforma inicial: Android nativo (minSdk 26, Kotlin, Jetpack Compose). Stack: SQLite local + Firebase (Auth, Firestore, Storage, Cloud Functions, FCM). iOS en el futuro puede usar el mismo proyecto Firebase.
- Idioma: español (es-CO). Moneda por defecto: COP. Zona horaria por defecto: `America/Bogota`. Ambas se configuran por hogar.
- Toda la información pertenece a un **hogar** (`household`). Un usuario puede pertenecer a varios hogares. En el MVP cada usuario tiene un solo hogar y es su único miembro, pero el modelo de datos ya admite varios miembros.
- La app funciona sin conexión para las operaciones esenciales y sincroniza cuando hay Internet.
- Los montos se guardan como enteros en unidades menores (`amount_minor`); nunca como `float`/`double`.

## 2. Actores

| Actor | Descripción |
|---|---|
| Propietario | Crea el hogar, administra todo, invita miembros (futuro). |
| Miembro (futuro) | Ve y edita la información del hogar según su rol. |
| Sistema | Tareas programadas: recurrencias, recordatorios, reportes mensuales, sincronización. |

## 3. Requisitos funcionales por módulo

Prioridad: **M** = MVP (fase 1), **2/3/4** = fase posterior (ver [ROADMAP.md](ROADMAP.md)).

### 3.1 Cuenta y hogar
| ID | Requisito | Prioridad |
|---|---|---|
| AUTH-1 | Registro con correo y contraseña (Firebase Auth), verificación de correo. Sin Firebase configurado, se mantiene la cuenta local actual. | M |
| AUTH-2 | Inicio de sesión, sesión persistente con renovación automática del token y cierre de sesión. | M |
| AUTH-3 | Recuperación de contraseña por correo. | M |
| HH-1 | Al registrarse se crea un hogar con moneda, zona horaria y categorías por defecto. | M |
| HH-2 | Editar nombre, moneda y zona horaria del hogar. | M |
| HH-3 | Invitar miembros por correo, roles (propietario/administrador/miembro), asignar tareas a miembros. | 4 |

### 3.2 Dashboard
| ID | Requisito | Prioridad |
|---|---|---|
| DASH-1 | Resumen del mes: ingresos, gastos, balance, % de presupuesto consumido. | M |
| DASH-2 | Próximos 7 días: facturas por pagar, tareas, recordatorios. | M |
| DASH-3 | Alertas: productos con bajo inventario, productos por vencer, presupuestos excedidos, facturas vencidas. | M |
| DASH-4 | Acciones rápidas: registrar gasto, agregar a la lista de compras, nueva tarea. | M |
| DASH-5 | Dashboard personalizable (mostrar, ocultar y reordenar tarjetas). | 3 |

### 3.3 Finanzas
| ID | Requisito | Prioridad |
|---|---|---|
| FIN-1 | Cuentas (efectivo, banco, tarjeta, ahorro) con saldo inicial y saldo calculado. | M |
| FIN-2 | Movimientos: ingreso, gasto, transferencia; fecha, monto, categoría, cuenta, descripción. | M |
| FIN-3 | Categorías de ingreso y gasto con color e icono; categorías por defecto editables. | M |
| FIN-4 | Presupuesto mensual por categoría; consumo y alerta al llegar al 80 % y al 100 %. | M |
| FIN-5 | Facturas recurrentes (servicios, arriendo, suscripciones): monto estimado, fecha de vencimiento, recurrencia, recordatorio. Al marcar "pagada" se crea el gasto. | M |
| FIN-6 | Metas de ahorro con objetivo, fecha y avance. | 2 |
| FIN-7 | Marcar movimientos como deducibles y adjuntar soporte para la declaración de renta. | 3 |

### 3.4 Compras
| ID | Requisito | Prioridad |
|---|---|---|
| SHOP-1 | Listas de compras (varias activas) con tienda opcional. | M |
| SHOP-2 | Productos de la lista: nombre o producto del catálogo, cantidad, unidad, prioridad, precio estimado. | M |
| SHOP-3 | Marcar como comprado con precio real; total estimado frente a total real. | M |
| SHOP-4 | Al cerrar una compra: (a) registrar un gasto con el total real y (b) sumar las cantidades al inventario. Ambas opciones se pueden desactivar. | M |
| SHOP-5 | Agregar automáticamente los productos con bajo inventario (con confirmación). | M |
| SHOP-6 | Agregar los ingredientes faltantes del plan de comidas. | 2 |
| SHOP-7 | Precios de D1/Ara, comparación entre tiendas e historial de precios. | 4 |

### 3.5 Inventario
| ID | Requisito | Prioridad |
|---|---|---|
| INV-1 | Catálogo de productos del hogar (nombre, unidad por defecto, categoría, código de barras opcional). | M |
| INV-2 | Existencias por ubicación (nevera, despensa, baño…), cantidad, mínimo deseado, fecha de vencimiento. | M |
| INV-3 | Ajustes rápidos (+/−, consumir, desechar), cada uno registrado como movimiento de inventario. | M |
| INV-4 | Alertas de bajo inventario (cantidad ≤ mínimo) y de vencimiento (N días antes, configurable). | M |
| INV-5 | Predicción de agotamiento según el consumo histórico. | 4 |

### 3.6 Planificación de comidas
| ID | Requisito | Prioridad |
|---|---|---|
| MEAL-1 | Recetas con ingredientes (producto, cantidad, unidad), porciones e instrucciones. | 2 |
| MEAL-2 | Calendario semanal: desayuno, almuerzo, cena y snacks; receta o texto libre. | 2 |
| MEAL-3 | Calcular los ingredientes de la semana, compararlos con el inventario y generar los faltantes. | 2 |
| MEAL-4 | Al marcar una comida como preparada, descontar sus ingredientes del inventario. | 2 |
| MEAL-5 | Sugerir recetas según el inventario disponible. | 4 |

### 3.7 Tareas
| ID | Requisito | Prioridad |
|---|---|---|
| TASK-1 | Tareas con título, descripción, área/ambiente, prioridad, fecha límite y estado. | M |
| TASK-2 | Tareas recurrentes: al completarlas se genera la siguiente ocurrencia. | M |
| TASK-3 | Recordatorio opcional por tarea. | M |
| TASK-4 | Asignación a miembros. | 4 |

### 3.8 Lavandería
| ID | Requisito | Prioridad |
|---|---|---|
| LAU-1 | Registrar lavadas: fecha, tipo de ropa, ciclo, temperatura, estado (lavando/secando/lista), costo opcional. | 2 |
| LAU-2 | Recordatorio al terminar el ciclo (temporizador) y rutina de lavado recurrente. | 2 |

### 3.9 Mantenimiento y reparaciones
| ID | Requisito | Prioridad |
|---|---|---|
| MNT-1 | Activos del hogar (electrodomésticos, instalaciones) con marca, modelo, fecha de compra y garantía. | 3 |
| MNT-2 | Reportar daños/reparaciones con estado, proveedor, costo (genera gasto) y fechas. | 3 |
| MNT-3 | Mantenimiento preventivo recurrente con recordatorio. | 3 |

### 3.10 Calendario
| ID | Requisito | Prioridad |
|---|---|---|
| CAL-1 | Vista unificada (agenda, semana y mes) de tareas, facturas, comidas, lavandería, recolección de residuos, mantenimiento y eventos manuales. | 2 |
| CAL-2 | Eventos manuales. | 2 |

### 3.11 Recordatorios y rutinas
| ID | Requisito | Prioridad |
|---|---|---|
| REM-1 | Recordatorios independientes o ligados a una entidad (factura, tarea, etc.), con recurrencia. | M |
| REM-2 | Notificaciones locales que funcionan sin conexión y se reprograman después de reiniciar el teléfono. | M |
| REM-3 | Acciones desde la notificación: "Hecho" y "Posponer". | 2 |
| REM-4 | Notificaciones push (FCM) entre miembros. | 4 |

### 3.12 Gestión de residuos
| ID | Requisito | Prioridad |
|---|---|---|
| WST-1 | Horario de recolección por tipo (ordinarios, aprovechables, orgánicos, peligrosos, voluminosos), con recurrencia, hora y recordatorio previo. | 2 |

### 3.13 Documentos
| ID | Requisito | Prioridad |
|---|---|---|
| DOC-1 | Subir documentos e imágenes (factura, garantía, contrato, recibo) a Cloud Storage for Firebase con tipo, fechas y vencimiento. | 3 |
| DOC-2 | Adjuntar documentos a movimientos, activos, reparaciones y facturas. | 3 |
| DOC-3 | Alerta de vencimiento de garantías y contratos. | 3 |

### 3.14 Reportes e historial
| ID | Requisito | Prioridad |
|---|---|---|
| REP-1 | Reporte mensual: gastos por categoría, presupuesto frente a real, compras, tareas completadas y comparación con el mes anterior. | 3 |
| REP-2 | Reporte generado el día 1 de cada mes y consultable en la app. Envío automático por correo con Cloud Functions (requiere el plan Blaze); sin Blaze, se comparte desde la app. | 3 |
| ACT-1 | Historial de actividad del hogar (quién hizo qué y cuándo). El MVP lo registra en el servidor; la pantalla llega en la fase 3. | M (registro) / 3 (UI) |

## 4. Automatizaciones (relaciones entre módulos)

| # | Disparador | Efecto | Fase |
|---|---|---|---|
| A1 | Compra cerrada | Gasto con el total real + entradas de inventario | M |
| A2 | Inventario ≤ mínimo | Sugerencia de agregar a la lista de compras | M |
| A3 | Factura marcada como pagada | Gasto vinculado + siguiente vencimiento | M |
| A4 | Tarea recurrente completada | Siguiente ocurrencia | M |
| A5 | Gasto registrado | Recalcular consumo del presupuesto y alertar | M |
| A6 | Plan semanal de comidas | Ingredientes necesarios − inventario → lista de compras | 2 |
| A7 | Comida preparada | Descontar ingredientes del inventario | 2 |
| A8 | Reparación con costo | Gasto vinculado | 3 |
| A9 | Fin de mes | Reporte generado y enviado por correo | 3 |

Las automatizaciones nunca son silenciosas: muestran lo que harán o lo que hicieron y se pueden deshacer o desactivar.

## 5. Requisitos no funcionales

| Área | Requisito |
|---|---|
| Offline | Crear, editar y consultar datos de los módulos del MVP sin conexión. Los cambios se sincronizan solos al recuperar la conexión. |
| Sincronización | Sin pérdida de datos ante cortes de red o cierre de la app; reintentos idempotentes. |
| Rendimiento | Arranque en frío < 2 s en un equipo de gama media; listas fluidas con más de 1 000 elementos. |
| UX | Tema oscuro por defecto (negro/blanco/verde), tema claro opcional; formularios rápidos de 3 o menos campos obligatorios; diseños adaptables a teléfono, plegable y tableta. |
| Accesibilidad | Contraste WCAG AA, objetivos táctiles ≥ 48 dp, etiquetas para TalkBack, soporte de tamaño de fuente del sistema. |
| Seguridad | Reglas de Firestore y Storage: acceso solo a miembros del hogar, con validación de campos; ninguna clave de cuenta de servicio en la app; contraseñas locales con PBKDF2 (existente). |
| Privacidad | Cumplimiento de la Ley 1581 de 2012 (habeas data): política de privacidad, exportación y eliminación de la cuenta. |
| Mantenibilidad | Arquitectura por capas y módulos; pruebas unitarias del dominio, pruebas de migraciones SQLite y DAOs, pruebas de sincronización y de reglas con Firebase Emulator Suite, CI en GitHub Actions. |
| Observabilidad | Firebase Crashlytics para fallos (fase 2); registro de errores de sincronización en `sync_outbox.last_error`. |

## 6. Fuera de alcance del MVP

Múltiples miembros, comidas y recetas, lavandería, residuos, calendario unificado, mantenimiento, documentos, reportes por correo, push, integraciones con tiendas, iOS.
