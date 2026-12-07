import Foundation

/// Schema v2: typed, household-scoped tables, identical to Android's (see docs/DATABASE.md), plus the iOS-only
/// `users` table for local accounts and `records` for the generic modules (habits, goals, avoided expenses).
public enum Schema {
    public static let version = 1

    static let common = """
    created_by TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER, version INTEGER NOT NULL DEFAULT 1, server_updated_at INTEGER
    """
    static let hh = "household_id TEXT NOT NULL REFERENCES household(id) ON DELETE CASCADE"

    /// Synced tables in dependency order (parents first) with their Firestore collection.
    public static let synced: [(table: String, collection: String)] = [
        ("account", "accounts"),
        ("category", "categories"),
        ("bill", "bills"),
        ("shopping_list", "shoppingLists"),
        ("fin_transaction", "transactions"),
        ("budget", "budgets"),
        ("savings_goal", "savingsGoals"),
        ("product", "products"),
        ("storage_location", "locations"),
        ("inventory_item", "inventoryItems"),
        ("inventory_movement", "inventoryMovements"),
        ("shopping_item", "shoppingItems"),
        ("task", "tasks"),
        ("reminder", "reminders"),
        ("recipe", "recipes"),
        ("recipe_ingredient", "recipeIngredients"),
        ("meal_plan_entry", "mealPlan"),
        ("calendar_event", "events"),
        ("laundry_load", "laundryLoads"),
        ("waste_schedule", "wasteSchedules"),
        ("asset", "assets"),
        ("repair", "repairs"),
        ("maintenance_plan", "maintenancePlans"),
        ("document", "documents"),
        ("activity_log", "activity"),
    ]

    public static func collection(of table: String) -> String? { synced.first { $0.table == table }?.collection }

    static let local: [String] = [
        """
        CREATE TABLE users (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, email TEXT NOT NULL UNIQUE COLLATE NOCASE,
            salt BLOB NOT NULL, password_hash BLOB NOT NULL, created_at INTEGER NOT NULL)
        """,
        """
        CREATE TABLE records (id INTEGER PRIMARY KEY AUTOINCREMENT, household_id TEXT NOT NULL, module TEXT NOT NULL, title TEXT NOT NULL,
            details TEXT NOT NULL DEFAULT '', amount_minor INTEGER NOT NULL DEFAULT 0, kind TEXT NOT NULL DEFAULT 'expense',
            status TEXT NOT NULL DEFAULT 'Pendiente', due_date TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)
        """,
        "CREATE INDEX records_by_module ON records(household_id, module, updated_at DESC)",
    ]

    public static var create: [String] {
        local + [
        """
        CREATE TABLE household (id TEXT PRIMARY KEY, name TEXT NOT NULL, currency TEXT NOT NULL DEFAULT 'COP', 
        timezone TEXT NOT NULL DEFAULT 'America/Bogota', owner_uid TEXT, \(common))
        """,
        """
        CREATE TABLE household_member (household_id TEXT NOT NULL REFERENCES household(id) ON DELETE CASCADE, 
        user_key TEXT NOT NULL, display_name TEXT NOT NULL, role TEXT NOT NULL CHECK (role IN ('OWNER','ADMIN','MEMBER')), 
        joined_at INTEGER NOT NULL, PRIMARY KEY (household_id, user_key))
        """,
        """
        CREATE TABLE sync_outbox (id INTEGER PRIMARY KEY AUTOINCREMENT, household_id TEXT NOT NULL, collection TEXT NOT NULL, 
        entity_id TEXT NOT NULL, payload TEXT NOT NULL, created_at INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT)
        """,
        """
        CREATE INDEX sync_outbox_order ON sync_outbox(household_id, id)
        """,
        """
        CREATE TABLE sync_state (household_id TEXT NOT NULL, collection TEXT NOT NULL, cursor_ms INTEGER NOT NULL DEFAULT 0, 
        PRIMARY KEY (household_id, collection))
        """,
        """
        CREATE TABLE activity_log (id TEXT PRIMARY KEY, \(hh), actor_key TEXT, entity_type TEXT NOT NULL, entity_id TEXT NOT NULL, 
        action TEXT NOT NULL CHECK (action IN ('CREATE','UPDATE','DELETE','AUTOMATION')), summary TEXT NOT NULL, \(common))
        """,
        """
        CREATE INDEX activity_by_date ON activity_log(household_id, created_at DESC)
        """,
        """
        CREATE TABLE account (id TEXT PRIMARY KEY, \(hh), name TEXT NOT NULL, 
        type TEXT NOT NULL CHECK (type IN ('CASH','BANK','CARD','SAVINGS')), opening_balance_minor INTEGER NOT NULL DEFAULT 0, 
        archived INTEGER NOT NULL DEFAULT 0, \(common))
        """,
        """
        CREATE TABLE category (id TEXT PRIMARY KEY, \(hh), parent_id TEXT REFERENCES category(id), name TEXT NOT NULL, 
        kind TEXT NOT NULL CHECK (kind IN ('EXPENSE','INCOME')), color TEXT, icon TEXT, is_default INTEGER NOT NULL DEFAULT 0, 
        archived INTEGER NOT NULL DEFAULT 0, \(common))
        """,
        """
        CREATE TABLE bill (id TEXT PRIMARY KEY, \(hh), name TEXT NOT NULL, payee TEXT, category_id TEXT REFERENCES category(id), 
        account_id TEXT REFERENCES account(id), expected_amount_minor INTEGER CHECK (expected_amount_minor >= 0), 
        recurrence_rule TEXT, next_due_on TEXT NOT NULL, remind_days_before INTEGER NOT NULL DEFAULT 2, 
        autopay INTEGER NOT NULL DEFAULT 0, active INTEGER NOT NULL DEFAULT 1, \(common))
        """,
        """
        CREATE TABLE shopping_list (id TEXT PRIMARY KEY, \(hh), name TEXT NOT NULL, store_name TEXT, 
        status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','COMPLETED','ARCHIVED')), completed_at INTEGER, \(common))
        """,
        """
        CREATE TABLE fin_transaction (id TEXT PRIMARY KEY, \(hh), type TEXT NOT NULL CHECK (type IN ('INCOME','EXPENSE','TRANSFER')), 
        amount_minor INTEGER NOT NULL CHECK (amount_minor > 0), account_id TEXT NOT NULL REFERENCES account(id), 
        to_account_id TEXT REFERENCES account(id), category_id TEXT REFERENCES category(id), occurred_on TEXT NOT NULL, 
        description TEXT, merchant TEXT, bill_id TEXT REFERENCES bill(id), bill_due_on TEXT, 
        shopping_list_id TEXT REFERENCES shopping_list(id), source_type TEXT, source_id TEXT, 
        tax_deductible INTEGER NOT NULL DEFAULT 0, \(common), 
        CHECK ((type = 'TRANSFER') = (to_account_id IS NOT NULL)), CHECK (type = 'TRANSFER' OR category_id IS NOT NULL))
        """,
        """
        CREATE INDEX txn_by_date ON fin_transaction(household_id, occurred_on DESC)
        """,
        """
        CREATE INDEX txn_by_category ON fin_transaction(household_id, category_id, occurred_on)
        """,
        """
        CREATE TABLE budget (id TEXT PRIMARY KEY, \(hh), month TEXT NOT NULL CHECK (month GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]'), 
        category_id TEXT NOT NULL REFERENCES category(id), limit_minor INTEGER NOT NULL CHECK (limit_minor >= 0), \(common))
        """,
        """
        CREATE TABLE savings_goal (id TEXT PRIMARY KEY, \(hh), name TEXT NOT NULL, target_minor INTEGER NOT NULL CHECK (target_minor > 0), 
        target_date TEXT, account_id TEXT REFERENCES account(id), \(common))
        """,
        """
        CREATE TABLE product (id TEXT PRIMARY KEY, \(hh), name TEXT NOT NULL COLLATE NOCASE, default_unit TEXT NOT NULL DEFAULT 'un', 
        category TEXT, barcode TEXT, \(common))
        """,
        """
        CREATE TABLE storage_location (id TEXT PRIMARY KEY, \(hh), name TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0, \(common))
        """,
        """
        CREATE TABLE inventory_item (id TEXT PRIMARY KEY, \(hh), product_id TEXT NOT NULL REFERENCES product(id), 
        location_id TEXT REFERENCES storage_location(id), quantity_milli INTEGER NOT NULL DEFAULT 0 CHECK (quantity_milli >= 0), 
        unit TEXT NOT NULL, min_quantity_milli INTEGER CHECK (min_quantity_milli >= 0), expires_on TEXT, opened_on TEXT, \(common))
        """,
        """
        CREATE INDEX inv_by_product ON inventory_item(household_id, product_id)
        """,
        """
        CREATE TABLE inventory_movement (id TEXT PRIMARY KEY, \(hh), inventory_item_id TEXT NOT NULL REFERENCES inventory_item(id), 
        delta_milli INTEGER NOT NULL CHECK (delta_milli <> 0), 
        reason TEXT NOT NULL CHECK (reason IN ('PURCHASE','CONSUME','ADJUST','EXPIRED','DISCARD','MEAL')), 
        source_type TEXT, source_id TEXT, occurred_at INTEGER NOT NULL, \(common))
        """,
        """
        CREATE TABLE shopping_item (id TEXT PRIMARY KEY, \(hh), list_id TEXT NOT NULL REFERENCES shopping_list(id) ON DELETE CASCADE, 
        product_id TEXT REFERENCES product(id), name TEXT NOT NULL, quantity_milli INTEGER NOT NULL DEFAULT 1000 CHECK (quantity_milli > 0), 
        unit TEXT NOT NULL DEFAULT 'un', priority TEXT NOT NULL DEFAULT 'NORMAL' CHECK (priority IN ('LOW','NORMAL','HIGH','URGENT')), 
        estimated_price_minor INTEGER CHECK (estimated_price_minor >= 0), actual_price_minor INTEGER CHECK (actual_price_minor >= 0), 
        status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','PURCHASED','SKIPPED')), 
        origin TEXT NOT NULL DEFAULT 'MANUAL' CHECK (origin IN ('MANUAL','LOW_STOCK','MEAL_PLAN')), 
        purchased_at INTEGER, sort_order INTEGER NOT NULL DEFAULT 0, \(common))
        """,
        """
        CREATE INDEX shopping_by_list ON shopping_item(list_id, status)
        """,
        """
        CREATE TABLE task (id TEXT PRIMARY KEY, \(hh), series_id TEXT, title TEXT NOT NULL, description TEXT, area TEXT, 
        priority TEXT NOT NULL DEFAULT 'NORMAL' CHECK (priority IN ('LOW','NORMAL','HIGH','URGENT')), 
        status TEXT NOT NULL DEFAULT 'TODO' CHECK (status IN ('TODO','IN_PROGRESS','DONE','CANCELLED')), 
        due_on TEXT, due_time TEXT, recurrence_rule TEXT, assignee_key TEXT, completed_at INTEGER, \(common))
        """,
        """
        CREATE INDEX task_by_status ON task(household_id, status, due_on)
        """,
        """
        CREATE TABLE reminder (id TEXT PRIMARY KEY, \(hh), title TEXT NOT NULL, body TEXT, remind_at INTEGER NOT NULL, 
        recurrence_rule TEXT, source_type TEXT, source_id TEXT, active INTEGER NOT NULL DEFAULT 1, \(common))
        """,
        """
        CREATE INDEX reminder_next ON reminder(household_id, active, remind_at)
        """,
        """
        CREATE TABLE recipe (id TEXT PRIMARY KEY, \(hh), name TEXT NOT NULL, servings INTEGER NOT NULL DEFAULT 2 CHECK (servings > 0), 
        prep_minutes INTEGER, instructions TEXT, \(common))
        """,
        """
        CREATE TABLE recipe_ingredient (id TEXT PRIMARY KEY, \(hh), recipe_id TEXT NOT NULL REFERENCES recipe(id) ON DELETE CASCADE, 
        product_id TEXT NOT NULL REFERENCES product(id), quantity_milli INTEGER NOT NULL CHECK (quantity_milli > 0), unit TEXT NOT NULL, 
        optional INTEGER NOT NULL DEFAULT 0, \(common))
        """,
        """
        CREATE TABLE meal_plan_entry (id TEXT PRIMARY KEY, \(hh), planned_on TEXT NOT NULL, 
        slot TEXT NOT NULL CHECK (slot IN ('BREAKFAST','LUNCH','DINNER','SNACK')), recipe_id TEXT REFERENCES recipe(id), 
        note TEXT, servings INTEGER, status TEXT NOT NULL DEFAULT 'PLANNED' CHECK (status IN ('PLANNED','COOKED','SKIPPED')), \(common), 
        CHECK (recipe_id IS NOT NULL OR note IS NOT NULL))
        """,
        """
        CREATE INDEX meal_by_date ON meal_plan_entry(household_id, planned_on)
        """,
        """
        CREATE TABLE calendar_event (id TEXT PRIMARY KEY, \(hh), title TEXT NOT NULL, description TEXT, location TEXT, 
        starts_at INTEGER NOT NULL, ends_at INTEGER, all_day INTEGER NOT NULL DEFAULT 0, recurrence_rule TEXT, \(common))
        """,
        """
        CREATE TABLE laundry_load (id TEXT PRIMARY KEY, \(hh), started_at INTEGER NOT NULL, 
        clothing_type TEXT NOT NULL CHECK (clothing_type IN ('WHITES','COLORS','DARKS','DELICATES','TOWELS','BEDDING','MIXED')), 
        cycle TEXT, temperature_c INTEGER, cycle_minutes INTEGER, 
        status TEXT NOT NULL DEFAULT 'WASHING' CHECK (status IN ('WASHING','DRYING','DONE')), 
        finished_at INTEGER, cost_minor INTEGER CHECK (cost_minor >= 0), notes TEXT, \(common))
        """,
        """
        CREATE TABLE waste_schedule (id TEXT PRIMARY KEY, \(hh), 
        waste_type TEXT NOT NULL CHECK (waste_type IN ('GENERAL','RECYCLABLE','ORGANIC','HAZARDOUS','BULKY')), 
        recurrence_rule TEXT NOT NULL, anchor_on TEXT NOT NULL, collection_time TEXT, 
        remind_minutes_before INTEGER NOT NULL DEFAULT 60, notes TEXT, active INTEGER NOT NULL DEFAULT 1, \(common))
        """,
        """
        CREATE TABLE asset (id TEXT PRIMARY KEY, \(hh), name TEXT NOT NULL, area TEXT, brand TEXT, model TEXT, serial_number TEXT, 
        purchased_on TEXT, warranty_until TEXT, notes TEXT, \(common))
        """,
        """
        CREATE TABLE repair (id TEXT PRIMARY KEY, \(hh), asset_id TEXT REFERENCES asset(id), title TEXT NOT NULL, description TEXT, 
        severity TEXT NOT NULL DEFAULT 'MEDIUM' CHECK (severity IN ('LOW','MEDIUM','HIGH','CRITICAL')), 
        status TEXT NOT NULL DEFAULT 'REPORTED' CHECK (status IN ('REPORTED','SCHEDULED','IN_PROGRESS','RESOLVED','CANCELLED')), 
        reported_on TEXT NOT NULL, scheduled_on TEXT, resolved_on TEXT, provider TEXT, cost_minor INTEGER CHECK (cost_minor >= 0), \(common))
        """,
        """
        CREATE TABLE maintenance_plan (id TEXT PRIMARY KEY, \(hh), asset_id TEXT REFERENCES asset(id), title TEXT NOT NULL, 
        recurrence_rule TEXT NOT NULL, next_due_on TEXT NOT NULL, estimated_cost_minor INTEGER, active INTEGER NOT NULL DEFAULT 1, \(common))
        """,
        """
        CREATE TABLE document (id TEXT PRIMARY KEY, \(hh), title TEXT NOT NULL, 
        type TEXT NOT NULL CHECK (type IN ('INVOICE','WARRANTY','CONTRACT','RECEIPT','TAX','OTHER')), 
        file_name TEXT NOT NULL, mime_type TEXT NOT NULL, size_bytes INTEGER NOT NULL, local_path TEXT NOT NULL, 
        issued_on TEXT, expires_on TEXT, linked_type TEXT, linked_id TEXT, \(common))
        """,
        ] + synced.map { "CREATE INDEX \($0.table)_live ON \($0.table)(household_id, deleted_at)" }
    }
    // Uniqueness (product names, one budget per category and month, one payment per bill occurrence) is enforced
    // by the services, not by UNIQUE indexes, so rows created offline on two devices still sync.

    /// Creates or upgrades the schema. Migrations are additive only: user data is never dropped.
    public static func migrate(_ db: SQLiteDatabase) throws {
        let v = db.userVersion
        if v < 1 {
            try db.transaction { for sql in create { try db.execute(sql) } }
        }
        db.userVersion = version
    }
}
