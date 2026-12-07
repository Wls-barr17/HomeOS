# HomeOS

**Tu hogar en una sola app:** finanzas, compras, inventario, comidas, tareas, recordatorios, lavandería, residuos, mantenimiento, documentos y reportes, todo conectado entre sí. Funciona sin internet, está en español y muestra los valores en **pesos colombianos** (`$ 1.000.000`) o **dólares** (`US$ 1,000.00`).

<p align="center">
  <img src="docs/screenshots/inicio.png" width="230" alt="Inicio con balance del mes, acciones rápidas y alertas">
  <img src="docs/screenshots/finanzas.png" width="230" alt="Movimientos del mes en Finanzas">
  <img src="docs/screenshots/compras.png" width="230" alt="Lista de compras con precios y aviso de bajo inventario">
</p>

## Descargar e instalar

1. En tu celular Android (8.0 o más reciente), abre la página de **[Releases](https://github.com/Wls-barr17/HomeOS/releases/latest)** y descarga el archivo `HomeOS-<versión>.apk`.
2. Ábrelo. Si Android lo pide, permite **instalar apps de origen desconocido** para tu navegador o administrador de archivos.
3. Abre **HomeOS** y toca **Crear una cuenta nueva**.

> Por ahora los datos se guardan solo en tu celular. Si desinstalas la app, se borran. El respaldo en la nube con Firebase está implementado, pero esta versión todavía no está conectada a un proyecto.
>
> En celulares Huawei, Xiaomi u Oppo, permite que la app se ejecute en segundo plano (*Ajustes → Batería → Inicio de aplicaciones*) para que lleguen los recordatorios.

## Qué puedes hacer

| | |
|---|---|
| 🏠 **Inicio** | Balance del mes, acciones rápidas, alertas, lo de los próximos 7 días, presupuestos y cuentas |
| 💰 **Finanzas** | Moneda del hogar a elegir: COP o USD. Ingresos, gastos y transferencias; presupuestos por categoría con aviso al 80 % y 100 %; facturas recurrentes; cuentas; metas de ahorro |
| 🛒 **Compras** | Listas con prioridad y precios. Al cerrar la compra se registra el gasto y lo comprado entra al inventario |
| 📦 **Inventario** | Existencias por lugar (nevera, despensa…), mínimos y fechas de vencimiento |
| 🍽️ **Comidas** | Plan semanal y recetas. Lo que falta va a la lista de compras y, al cocinar, se descuenta del inventario |
| ✅ **Tareas y recordatorios** | Prioridad, fecha, hora y repetición; notificaciones con *Posponer 1 h* o *Hecho* |
| 📅 **Calendario** | Tareas, facturas, comidas, recolección de basura, mantenimientos y eventos en un solo lugar |
| 🧺 **Lavandería · Residuos · Mantenimiento** | Lavadas y ciclos, horarios del camión de la basura, reparaciones, mantenimiento preventivo y garantías |
| 📄 **Documentos** | Facturas, garantías y contratos en PDF o foto, con aviso antes de que venzan |
| 📊 **Reportes** | Resumen mensual por categoría y presupuesto, para compartir por correo |

### Todo se conecta

- Cerrar una **compra** → crea el **gasto** y suma al **inventario**.
- **Bajo inventario** → se agrega a la **lista de compras**.
- **Pagar una factura** → crea el gasto y pasa al siguiente vencimiento.
- **Plan de comidas** → los ingredientes que faltan van a la lista. Al **cocinar**, se descuentan del inventario.
- **Tarea recurrente** → al completarla se crea la siguiente.
- **Reparación** resuelta → su costo queda como gasto de mantenimiento.
- El **día 1 de cada mes** llega el aviso del reporte del mes anterior.

## Capturas

<p align="center">
  <img src="docs/screenshots/presupuestos.png" width="180" alt="Presupuestos por categoría">
  <img src="docs/screenshots/inventario.png" width="180" alt="Inventario por ubicación con vencimientos">
  <img src="docs/screenshots/comidas.png" width="180" alt="Plan semanal de comidas">
  <img src="docs/screenshots/tareas.png" width="180" alt="Tareas agrupadas por fecha">
</p>
<p align="center">
  <img src="docs/screenshots/calendario.png" width="180" alt="Calendario con todo lo programado">
  <img src="docs/screenshots/mantenimiento.png" width="180" alt="Reparaciones y mantenimiento">
  <img src="docs/screenshots/reportes.png" width="180" alt="Reporte mensual por categoría">
</p>

<sub>Las capturas usan datos de ejemplo.</sub>

## Para desarrolladores

Kotlin · Jetpack Compose Material 3 · SQLite (`SQLiteOpenHelper`) · Firebase Auth + Cloud Firestore · WorkManager · AlarmManager.

```powershell
.\gradlew.bat :app:assembleDebug                                     # APK en app/build/outputs/apk/debug/
.\gradlew.bat :app:testDebugUnitTest :app:connectedDebugAndroidTest   # pruebas (las segundas con emulador)
cd firebase-tests; npm install; npm test                              # reglas de Firestore
```

Abre la carpeta raíz en Android Studio y ejecuta `app`. Sin `app/google-services.json` la app trabaja en modo local. Para conectar Firebase, sigue [docs/INTEGRATIONS_SETUP.md](docs/INTEGRATIONS_SETUP.md).

| Documento | Contenido |
|---|---|
| [REQUIREMENTS](docs/REQUIREMENTS.md) | Requisitos por módulo |
| [ARCHITECTURE](docs/ARCHITECTURE.md) | Arquitectura, sincronización, automatizaciones, Firebase |
| [DATABASE](docs/DATABASE.md) | Tablas, migración desde la versión 1 |
| [ROADMAP](docs/ROADMAP.md) | Estado por fase y lo que falta |
| [TESTING](docs/TESTING.md) · [SECURITY](docs/SECURITY.md) · [USER_GUIDE](docs/USER_GUIDE.md) | Pruebas, seguridad, guía de uso |

## Límites actuales

- Falta conectar y probar la sincronización con un proyecto Firebase real. Las reglas sí están probadas con el emulador.
- Al conectar Firebase, las cuentas locales existentes no se pasan solas a la nube.
- Los archivos de documentos se quedan en el celular, y el reporte mensual se comparte a mano.
- Un solo miembro por hogar. Las invitaciones, los precios de tiendas (D1/Ara), las predicciones y la versión para iOS están planeados.
