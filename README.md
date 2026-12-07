# HomeOS

**Your home in a single app:** finances, shopping, inventory, meals, tasks, reminders, laundry, waste, maintenance, documents and reports, all connected to each other. It works offline, is available in **English and Spanish** (selectable in *Settings → Language*), and shows amounts in **Colombian pesos** (`$ 1.000.000`) or **US dollars** (`US$ 1,000.00`).

<p align="center">
  <img src="docs/screenshots/inicio.png" width="230" alt="Home with the month's balance, quick actions and alerts">
  <img src="docs/screenshots/finanzas.png" width="230" alt="The month's transactions in Finance">
  <img src="docs/screenshots/compras.png" width="230" alt="Active shopping list and completed trips">
</p>

## Download and install

1. On your Android phone (8.0 or newer), open the **[Releases](https://github.com/Wls-barr17/HomeOS/releases/latest)** page and download the `HomeOS-<version>.apk` file.
2. Open it. If Android asks, allow **installing apps from unknown sources** for your browser or file manager.
3. Open **HomeOS** and tap **Create a new account**. You can switch between English and Español on the sign-in screen.

> For now, data is stored only on your phone. If you uninstall the app, it is deleted. Cloud backup with Firebase is implemented, but this version is not connected to a project yet.
>
> On Huawei, Xiaomi or Oppo phones, allow the app to run in the background (*Settings → Battery → App launch*) so reminders arrive.

## What you can do

| | |
|---|---|
| 🏠 **Home** | The month's balance, quick actions, alerts, what's coming in the next 7 days, budgets and accounts |
| 💰 **Finances** | Household currency of your choice: COP or USD. Income, expenses and transfers; budgets per category with alerts at 80 % and 100 %; recurring bills; accounts; savings goals |
| 🛒 **Shopping** | Lists with priority and prices. Closing a trip records the expense and moves what you bought into inventory |
| 📦 **Inventory** | Stock by location (fridge, pantry…), minimums and expiration dates |
| 🍽️ **Meals** | Weekly plan and recipes. Missing ingredients go to the shopping list and, when you cook, they are deducted from inventory |
| ✅ **Tasks and reminders** | Priority, date, time and repetition; notifications with *Snooze 1 h* or *Done* |
| 📅 **Calendar** | Tasks, bills, meals, garbage collection, maintenance and events in one place |
| 🧺 **Laundry · Waste · Maintenance** | Loads and cycles, garbage truck schedules, repairs, preventive maintenance and warranties |
| 📄 **Documents** | Bills, warranties and contracts as PDF or photo, with an alert before they expire |
| 📊 **Reports** | Monthly summary by category and budget, to share by email |

### Everything is connected

- Closing a **shopping trip** → creates the **expense** and adds to **inventory**.
- **Low stock** → gets added to the **shopping list**.
- **Paying a bill** → creates the expense and moves to the next due date.
- **Meal plan** → missing ingredients go to the list. When you **cook**, they are deducted from inventory.
- **Recurring task** → completing it creates the next one.
- Resolved **repair** → its cost is recorded as a maintenance expense.
- On the **1st of every month** you get a notice for the previous month's report.

## Screenshots

<p align="center">
  <img src="docs/screenshots/presupuestos.png" width="180" alt="Budgets by category">
  <img src="docs/screenshots/inventario.png" width="180" alt="Inventory by location with expiration dates">
  <img src="docs/screenshots/comidas.png" width="180" alt="Weekly meal plan">
  <img src="docs/screenshots/tareas.png" width="180" alt="Tasks grouped by date">
</p>
<p align="center">
  <img src="docs/screenshots/calendario.png" width="180" alt="Calendar with everything scheduled">
  <img src="docs/screenshots/mantenimiento.png" width="180" alt="Repairs and maintenance">
  <img src="docs/screenshots/reportes.png" width="180" alt="Monthly report by category">
</p>

<sub>Screenshots use sample data. Switch to Spanish in *Settings → Language*.</sub>

## For developers

Kotlin · Jetpack Compose Material 3 · SQLite (`SQLiteOpenHelper`) · Firebase Auth + Cloud Firestore · WorkManager · AlarmManager.

```powershell
.\gradlew.bat :app:assembleDebug                                     # APK in app/build/outputs/apk/debug/
.\gradlew.bat :app:testDebugUnitTest :app:connectedDebugAndroidTest   # tests (the second set needs an emulator)
cd firebase-tests; npm install; npm test                              # Firestore rules
```

Open the root folder in Android Studio and run `app`. Without `app/google-services.json` the app runs in local mode. To connect Firebase, follow [docs/INTEGRATIONS_SETUP.md](docs/INTEGRATIONS_SETUP.md).

| Document | Contents |
|---|---|
| [REQUIREMENTS](docs/REQUIREMENTS.md) | Requirements by module |
| [ARCHITECTURE](docs/ARCHITECTURE.md) | Architecture, sync, automations, Firebase |
| [DATABASE](docs/DATABASE.md) | Tables, migration from version 1 |
| [ROADMAP](docs/ROADMAP.md) | Status by phase and what's left |
| [TESTING](docs/TESTING.md) · [SECURITY](docs/SECURITY.md) · [USER_GUIDE](docs/USER_GUIDE.md) | Testing, security, user guide |

## Current limitations

- Sync still needs to be connected to and tested against a real Firebase project. The rules are tested with the emulator.
- When Firebase is connected, existing local accounts are not moved to the cloud automatically.
- Document files stay on the phone, and the monthly report is shared manually.
- One member per household. Invitations, store prices (D1/Ara), predictions and an iOS version are planned.
