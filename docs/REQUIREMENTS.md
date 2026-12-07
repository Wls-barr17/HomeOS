# HomeOS — Requirements

Version 1.0 · 2026-12-06 · Status: basis for the implementation (see status by phase in ROADMAP.md)

Principle: **centralize, organize, automate and analyze home management.**

Related documents: [ARCHITECTURE.md](ARCHITECTURE.md) · [DATABASE.md](DATABASE.md) · [ROADMAP.md](ROADMAP.md)

---

## 1. Scope and assumptions

- Initial platform: native Android (minSdk 26, Kotlin, Jetpack Compose). Stack: local SQLite + Firebase (Auth, Firestore, Storage, Cloud Functions, FCM). A future iOS app can use the same Firebase project.
- Language: English by default, Spanish (es-CO) selectable per device (originally Spanish only; English added in 2.2.0). Default currency: COP. Default time zone: `America/Bogota`. Both are configured per household.
- All information belongs to a **household** (`household`). A user can belong to several households. In the MVP each user has a single household and is its only member, but the data model already supports multiple members.
- The app works offline for essential operations and syncs when there is an Internet connection.
- Amounts are stored as integers in minor units (`amount_minor`); never as `float`/`double`.

## 2. Actors

| Actor | Description |
|---|---|
| Owner | Creates the household, manages everything, invites members (future). |
| Member (future) | Views and edits household information according to their role. |
| System | Scheduled jobs: recurrences, reminders, monthly reports, sync. |

## 3. Functional requirements by module

Priority: **M** = MVP (phase 1), **2/3/4** = later phase (see [ROADMAP.md](ROADMAP.md)).

### 3.1 Account and household
| ID | Requirement | Priority |
|---|---|---|
| AUTH-1 | Sign-up with email and password (Firebase Auth), email verification. Without Firebase configured, the current local account is kept. | M |
| AUTH-2 | Sign-in, persistent session with automatic token refresh, and sign-out. | M |
| AUTH-3 | Password recovery by email. | M |
| HH-1 | On sign-up, a household is created with currency, time zone and default categories. | M |
| HH-2 | Edit the household's name, currency and time zone. | M |
| HH-3 | Invite members by email, roles (owner/admin/member), assign tasks to members. | 4 |

### 3.2 Dashboard
| ID | Requirement | Priority |
|---|---|---|
| DASH-1 | Month summary: income, expenses, balance, % of budget used. | M |
| DASH-2 | Next 7 days: bills to pay, tasks, reminders. | M |
| DASH-3 | Alerts: low-stock products, expiring products, exceeded budgets, overdue bills. | M |
| DASH-4 | Quick actions: record an expense, add to the shopping list, new task. | M |
| DASH-5 | Customizable dashboard (show, hide and reorder cards). | 3 |

### 3.3 Finances
| ID | Requirement | Priority |
|---|---|---|
| FIN-1 | Accounts (cash, bank, card, savings) with opening balance and calculated balance. | M |
| FIN-2 | Transactions: income, expense, transfer; date, amount, category, account, description. | M |
| FIN-3 | Income and expense categories with color and icon; editable default categories. | M |
| FIN-4 | Monthly budget per category; usage and alert at 80 % and 100 %. | M |
| FIN-5 | Recurring bills (utilities, rent, subscriptions): estimated amount, due date, recurrence, reminder. Marking it "paid" creates the expense. | M |
| FIN-6 | Savings goals with target, date and progress. | 2 |
| FIN-7 | Mark transactions as tax-deductible and attach receipts for the income tax return. | 3 |

### 3.4 Shopping
| ID | Requirement | Priority |
|---|---|---|
| SHOP-1 | Shopping lists (several active) with an optional store. | M |
| SHOP-2 | List items: name or catalog product, quantity, unit, priority, estimated price. | M |
| SHOP-3 | Mark as purchased with the actual price; estimated total vs. actual total. | M |
| SHOP-4 | When closing a shopping trip: (a) record an expense with the actual total and (b) add the quantities to inventory. Both options can be turned off. | M |
| SHOP-5 | Automatically add low-stock products (with confirmation). | M |
| SHOP-6 | Add the missing ingredients from the meal plan. | 2 |
| SHOP-7 | D1/Ara prices, comparison between stores and price history. | 4 |

### 3.5 Inventory
| ID | Requirement | Priority |
|---|---|---|
| INV-1 | Household product catalog (name, default unit, category, optional barcode). | M |
| INV-2 | Stock by location (fridge, pantry, bathroom…), quantity, desired minimum, expiration date. | M |
| INV-3 | Quick adjustments (+/−, consume, discard), each recorded as an inventory movement. | M |
| INV-4 | Low-stock alerts (quantity ≤ minimum) and expiration alerts (N days before, configurable). | M |
| INV-5 | Depletion prediction based on historical consumption. | 4 |

### 3.6 Meal planning
| ID | Requirement | Priority |
|---|---|---|
| MEAL-1 | Recipes with ingredients (product, quantity, unit), servings and instructions. | 2 |
| MEAL-2 | Weekly calendar: breakfast, lunch, dinner and snacks; recipe or free text. | 2 |
| MEAL-3 | Calculate the week's ingredients, compare them with inventory and generate the missing ones. | 2 |
| MEAL-4 | When a meal is marked as cooked, deduct its ingredients from inventory. | 2 |
| MEAL-5 | Suggest recipes based on available inventory. | 4 |

### 3.7 Tasks
| ID | Requirement | Priority |
|---|---|---|
| TASK-1 | Tasks with title, description, area/room, priority, due date and status. | M |
| TASK-2 | Recurring tasks: completing one generates the next occurrence. | M |
| TASK-3 | Optional reminder per task. | M |
| TASK-4 | Assignment to members. | 4 |

### 3.8 Laundry
| ID | Requirement | Priority |
|---|---|---|
| LAU-1 | Record loads: date, clothing type, cycle, temperature, status (washing/drying/done), optional cost. | 2 |
| LAU-2 | Reminder when the cycle ends (timer) and recurring laundry routine. | 2 |

### 3.9 Maintenance and repairs
| ID | Requirement | Priority |
|---|---|---|
| MNT-1 | Household assets (appliances, fixtures) with brand, model, purchase date and warranty. | 3 |
| MNT-2 | Report damage/repairs with status, provider, cost (creates an expense) and dates. | 3 |
| MNT-3 | Recurring preventive maintenance with a reminder. | 3 |

### 3.10 Calendar
| ID | Requirement | Priority |
|---|---|---|
| CAL-1 | Unified view (agenda, week and month) of tasks, bills, meals, laundry, waste collection, maintenance and manual events. | 2 |
| CAL-2 | Manual events. | 2 |

### 3.11 Reminders and routines
| ID | Requirement | Priority |
|---|---|---|
| REM-1 | Standalone reminders or reminders linked to an entity (bill, task, etc.), with recurrence. | M |
| REM-2 | Local notifications that work offline and are rescheduled after the phone reboots. | M |
| REM-3 | Actions from the notification: "Done" and "Snooze". | 2 |
| REM-4 | Push notifications (FCM) between members. | 4 |

### 3.12 Waste management
| ID | Requirement | Priority |
|---|---|---|
| WST-1 | Collection schedule by type (general, recyclable, organic, hazardous, bulky), with recurrence, time and advance reminder. | 2 |

### 3.13 Documents
| ID | Requirement | Priority |
|---|---|---|
| DOC-1 | Upload documents and images (bill, warranty, contract, receipt) to Cloud Storage for Firebase with type, dates and expiration. | 3 |
| DOC-2 | Attach documents to transactions, assets, repairs and bills. | 3 |
| DOC-3 | Expiration alert for warranties and contracts. | 3 |

### 3.14 Reports and history
| ID | Requirement | Priority |
|---|---|---|
| REP-1 | Monthly report: expenses by category, budget vs. actual, shopping, completed tasks and comparison with the previous month. | 3 |
| REP-2 | Report generated on the 1st of each month and viewable in the app. Automatic email delivery with Cloud Functions (requires the Blaze plan); without Blaze, it is shared from the app. | 3 |
| ACT-1 | Household activity history (who did what and when). The MVP records it on the server; the screen arrives in phase 3. | M (logging) / 3 (UI) |

## 4. Automations (relationships between modules)

| # | Trigger | Effect | Phase |
|---|---|---|---|
| A1 | Shopping trip closed | Expense with the actual total + inventory entries | M |
| A2 | Inventory ≤ minimum | Suggestion to add to the shopping list | M |
| A3 | Bill marked as paid | Linked expense + next due date | M |
| A4 | Recurring task completed | Next occurrence | M |
| A5 | Expense recorded | Recalculate budget usage and alert | M |
| A6 | Weekly meal plan | Required ingredients − inventory → shopping list | 2 |
| A7 | Meal cooked | Deduct ingredients from inventory | 2 |
| A8 | Repair with a cost | Linked expense | 3 |
| A9 | End of month | Report generated and sent by email | 3 |

Automations are never silent: they show what they will do or what they did, and they can be undone or turned off.

## 5. Non-functional requirements

| Area | Requirement |
|---|---|
| Offline | Create, edit and view data in the MVP modules offline. Changes sync automatically when the connection returns. |
| Sync | No data loss on network drops or app close; idempotent retries. |
| Performance | Cold start < 2 s on a mid-range device; smooth lists with more than 1,000 items. |
| UX | Dark theme by default (black/white/green), optional light theme; quick forms with 3 or fewer required fields; adaptive layouts for phone, foldable and tablet. |
| Localization | English by default and Spanish, selectable in Settings and on the sign-in screen; dates formatted in the chosen language; amounts in the household currency. |
| Accessibility | WCAG AA contrast, touch targets ≥ 48 dp, TalkBack labels, support for the system font size. |
| Security | Firestore and Storage rules: access for household members only, with field validation; no service account key in the app; local passwords with PBKDF2 (existing). |
| Privacy | Compliance with Colombia's Law 1581 of 2012 (habeas data): privacy policy, account export and deletion. |
| Maintainability | Layered, modular architecture; domain unit tests, SQLite migration and DAO tests, sync and rules tests with Firebase Emulator Suite, CI on GitHub Actions. |
| Observability | Firebase Crashlytics for crashes (phase 2); sync errors logged in `sync_outbox.last_error`. |

## 6. Out of scope for the MVP

Multiple members, meals and recipes, laundry, waste, unified calendar, maintenance, documents, email reports, push, store integrations, iOS.
