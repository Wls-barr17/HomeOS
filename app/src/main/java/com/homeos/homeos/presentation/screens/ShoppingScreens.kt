package com.homeos.homeos.presentation.screens

import com.homeos.homeos.core.tr
import com.homeos.homeos.data.service.Defaults
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Money
import com.homeos.homeos.core.Qty
import com.homeos.homeos.data.service.ListSummary
import com.homeos.homeos.data.service.StockRow
import com.homeos.homeos.domain.*
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.Route
import com.homeos.homeos.presentation.components.*
import com.homeos.homeos.presentation.query

@Composable
fun ShoppingScreen(vm: HomeViewModel) {
    val s = vm.c.shopping
    val lists by vm.query(*s.tables, initial = emptyList<ListSummary>()) { s.lists() }
    var newList by remember { mutableStateOf(false) }
    ScreenScaffold(tr("Compras", "Shopping"), onBack = vm.backAction, fab = { AddFab(tr("Lista", "List")) { newList = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            val active = lists.filter { it.list.status == ListStatus.ACTIVE }
            val done = lists.filter { it.list.status == ListStatus.COMPLETED }
            if (active.isEmpty()) item { EmptyState(Icons.Filled.ShoppingCart, tr("Sin listas activas", "No active lists"), tr("Crea una lista de mercado. Al cerrarla se registra el gasto y se actualiza el inventario.", "Create a grocery list. Closing it records the expense and updates your inventory.")) }
            items(active, key = { it.list.id }) { l ->
                HomeCard(onClick = { vm.go(Route.ShoppingList(l.list.id)) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(l.list.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                            Text(listOfNotNull(l.list.storeName, plural(l.pending, tr("pendiente", "pending"), tr("pendientes", "pending")), plural(l.purchased, tr("comprado", "bought"), tr("comprados", "bought"))).joinToString(" · "),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Column(horizontalAlignment = Alignment.End) {
                            Text(money(l.estimatedMinor), fontWeight = FontWeight.Bold)
                            Text(tr("estimado", "estimated"), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    val total = l.pending + l.purchased
                    if (total > 0) { Spacer(Modifier.height(8.dp)); LinearProgressIndicator(progress = { l.purchased.toFloat() / total }, Modifier.fillMaxWidth(), drawStopIndicator = {}) }
                }
            }
            if (done.isNotEmpty()) {
                item { SectionTitle(tr("Compras cerradas", "Completed trips")) }
                items(done.take(20), key = { it.list.id }) { l ->
                    ListRow(l.list.name, listOfNotNull(l.list.completedAt?.let { Dates.showDateTime(it) }, l.list.storeName).joinToString(" · "),
                        money(l.actualMinor), muted = true, onClick = { vm.go(Route.ShoppingList(l.list.id)) })
                }
            }
        }
    }
    if (newList) ListDialog(vm, null) { newList = false }
}

@Composable
private fun ListDialog(vm: HomeViewModel, existing: ShoppingList?, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing?.name ?: Defaults.GROCERY_LIST.label) }
    var store by remember { mutableStateOf(existing?.storeName.orEmpty()) }
    FormDialog(if (existing == null) tr("Nueva lista", "New list") else tr("Editar lista", "Edit list"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Lista eliminada.", "List deleted.")) { vm.c.shopping.deleteList(it.id) }; onDismiss(); vm.back() } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe un nombre.", "Enter a name.")
            val l = (existing ?: ShoppingList(householdId = vm.c.store.hid, name = name)).copy(name = name.trim(), storeName = store.ifBlank { null })
            vm.run(null, onDismiss) { vm.c.shopping.saveList(l) }
            null
        }) {
        TextInput(name, { name = it }, tr("Nombre", "Name"))
        TextInput(store, { store = it }, tr("Tienda (D1, Ara, Éxito…; opcional)", "Store (optional)"))
    }
}

@Composable
fun ShoppingListScreen(vm: HomeViewModel, listId: String) {
    val s = vm.c.shopping
    val list by vm.query(*s.tables, keys = arrayOf(listId), initial = null as ShoppingList?) { s.list(listId) }
    val items by vm.query(*s.tables, keys = arrayOf(listId), initial = emptyList<ShoppingItem>()) { s.items(listId) }
    val low by vm.query(*vm.c.inventory.tables, initial = emptyList<StockRow>()) { vm.c.inventory.lowStock() }
    var editing by remember { mutableStateOf<ShoppingItem?>(null) }
    var adding by remember { mutableStateOf(false) }
    var editList by remember { mutableStateOf(false) }
    var closing by remember { mutableStateOf(false) }
    var pricing by remember { mutableStateOf<ShoppingItem?>(null) }
    val l = list ?: return
    val readOnly = l.status != ListStatus.ACTIVE

    ScreenScaffold(l.name, onBack = vm.backAction, subtitle = l.storeName, actions = {
        if (!readOnly) IconButton(onClick = { editList = true }) { Icon(Icons.Filled.Edit, tr("Editar lista", "Edit list")) }
    }, fab = { if (!readOnly) AddFab(tr("Producto", "Item")) { adding = true } }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            val purchased = items.filter { it.status == ItemStatus.PURCHASED }
            item {
                HomeCard(highlight = true) {
                    Row {
                        StatValue(tr("Estimado", "Estimated"), money(items.filter { it.status != ItemStatus.SKIPPED }.sumOf { s.lineEstimate(it) }), modifier = Modifier.weight(1f))
                        StatValue(tr("En el carrito", "In cart"), money(purchased.sumOf { it.actualPriceMinor ?: s.lineEstimate(it) }), modifier = Modifier.weight(1f))
                    }
                    if (!readOnly && purchased.isNotEmpty()) {
                        Spacer(Modifier.height(8.dp))
                        Button(onClick = { closing = true }, modifier = Modifier.fillMaxWidth()) { Icon(Icons.Filled.DoneAll, null); Spacer(Modifier.width(8.dp)); Text(tr("Cerrar compra", "Finish shopping")) }
                    }
                }
            }
            if (!readOnly && low.isNotEmpty()) item {
                HomeCard {
                    Text(plural(low.size, tr("producto", "item"), tr("productos", "items")) + tr(" con bajo inventario", " running low"), fontWeight = FontWeight.SemiBold)
                    Text(low.take(5).joinToString(", ") { it.product.name }, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    TextButton(onClick = { vm.run(null) { val n = s.addLowStock(listId, low); vm.say(if (n == 0) tr("Ya estaban en la lista.", "Already on the list.") else plural(n, tr("producto agregado", "item added"), tr("productos agregados", "items added")) + ".") } }) { Text(tr("Agregar a esta lista", "Add to this list")) }
                }
            }
            if (items.isEmpty()) item { EmptyState(Icons.Filled.AddShoppingCart, tr("Lista vacía", "Empty list"), tr("Agrega productos con cantidad y precio estimado.", "Add items with quantity and estimated price.")) }
            items(items, key = { it.id }) { i ->
                val done = i.status == ItemStatus.PURCHASED
                Card(shape = MaterialTheme.shapes.large, colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface), onClick = { if (!readOnly) editing = i }) {
                    Row(Modifier.padding(horizontal = 8.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(checked = done, enabled = !readOnly && i.status != ItemStatus.SKIPPED, onCheckedChange = {
                            if (!done && i.actualPriceMinor == null) pricing = i else vm.run(null) { s.togglePurchased(i) }
                        })
                        Column(Modifier.weight(1f)) {
                            Text(i.name, fontWeight = FontWeight.SemiBold, textDecoration = if (done || i.status == ItemStatus.SKIPPED) TextDecoration.LineThrough else null)
                            Text(listOfNotNull("${Qty.format(i.quantityMilli)} ${Qty.unitLabel(i.unit)}", i.priority.takeIf { it != Priority.NORMAL }?.label,
                                i.origin.takeIf { it != ItemOrigin.MANUAL }?.label, i.status.takeIf { it == ItemStatus.SKIPPED }?.label).joinToString(" · "),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        (i.actualPriceMinor ?: s.lineEstimate(i).takeIf { it > 0 })?.let { Text(money(it), fontWeight = FontWeight.SemiBold, color = if (i.actualPriceMinor != null) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant) }
                        if (i.priority == Priority.HIGH || i.priority == Priority.URGENT) Icon(Icons.Filled.PriorityHigh, tr("Prioridad alta", "High priority"), tint = StatusColors.warning)
                    }
                }
            }
        }
    }
    if (adding) ItemDialog(vm, listId, null) { adding = false }
    editing?.let { ItemDialog(vm, listId, it) { editing = null } }
    if (editList) ListDialog(vm, l) { editList = false }
    if (closing) CloseListDialog(vm, l, items) { closing = false }
    pricing?.let { item ->
        var price by remember(item.id) { mutableStateOf(Money.editable(s.lineEstimate(item).takeIf { it > 0 })) }
        FormDialog(tr("Comprado: ${item.name}", "Bought: ${item.name}"), { pricing = null }, saveLabel = tr("Marcar comprado", "Mark as bought"), onSave = {
            val p = moneyOrNull(price)
            if (price.isNotBlank() && p == null) return@FormDialog tr("El precio no es válido.", "Invalid price.")
            vm.run(null) { s.togglePurchased(item, p) }; pricing = null; null
        }) {
            Text("${Qty.format(item.quantityMilli)} ${Qty.unitLabel(item.unit)}", color = MaterialTheme.colorScheme.onSurfaceVariant)
            MoneyInput(price, { price = it }, tr("Precio pagado por la línea (opcional)", "Price paid for this line (optional)"))
        }
    }
}

@Composable
private fun ItemDialog(vm: HomeViewModel, listId: String, existing: ShoppingItem?, onDismiss: () -> Unit) {
    val products by vm.query("product", initial = emptyList<Product>()) { vm.c.inventory.products() }
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    var qty by remember { mutableStateOf(Qty.format(existing?.quantityMilli ?: 1000)) }
    var unit by remember { mutableStateOf(existing?.unit ?: Qty.DEFAULT_UNIT) }
    var priority by remember { mutableStateOf(existing?.priority ?: Priority.NORMAL) }
    var price by remember { mutableStateOf(Money.editable(existing?.estimatedPriceMinor)) }
    var lastPrice by remember { mutableStateOf<Long?>(null) }
    val suggestions = if (name.length >= 2 && existing == null) products.filter { it.name.contains(name.trim(), true) && !it.name.equals(name.trim(), true) }.take(4) else emptyList()
    FormDialog(if (existing == null) tr("Agregar producto", "Add item") else tr("Editar producto", "Edit item"), onDismiss,
        onDelete = existing?.let { { vm.run(null, onDismiss) { vm.c.shopping.deleteItem(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe el producto.", "Enter an item.")
            val q = Qty.parse(qty)?.takeIf { it > 0 } ?: return@FormDialog tr("La cantidad no es válida.", "Invalid quantity.")
            val p = moneyOrNull(price)
            if (price.isNotBlank() && p == null) return@FormDialog tr("El precio no es válido.", "Invalid price.")
            vm.run(null, onDismiss) {
                if (existing == null) vm.c.shopping.addItem(listId, name, q, unit, priority, p)
                else vm.c.shopping.saveItem(existing.copy(name = name.trim(), quantityMilli = q, unit = unit, priority = priority, estimatedPriceMinor = p))
            }
            null
        }) {
        TextInput(name, { name = it }, tr("Producto", "Item"))
        if (suggestions.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            suggestions.forEach { p ->
                SuggestionChip(onClick = { name = p.name; unit = p.defaultUnit; vm.load({ vm.c.shopping.lastPrice(p.id) }) { lastPrice = it; if (price.isBlank() && it != null) price = Money.editable(it) } },
                    label = { Text(p.name) })
            }
        }
        QtyInput(qty, { qty = it }, unit, { unit = it })
        MoneyInput(price, { price = it }, tr("Precio estimado por unidad (opcional)", "Estimated price per unit (optional)"))
        lastPrice?.let { Text(tr("Último precio pagado: ${money(it)} por ${Qty.unitLabel(unit)}", "Last price paid: ${money(it)} per ${Qty.unitLabel(unit)}"), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        Dropdown(tr("Prioridad", "Priority"), Priority.entries.map { it to it.label }, priority, { priority = it })
        if (existing != null && existing.status == ItemStatus.PENDING) TextButton(onClick = { vm.run(null, onDismiss) { vm.c.shopping.skip(existing) } }) { Text(tr("Descartar (no se comprará)", "Skip (won't be bought)")) }
    }
}

@Composable
private fun CloseListDialog(vm: HomeViewModel, list: ShoppingList, items: List<ShoppingItem>, onDismiss: () -> Unit) {
    val f = vm.c.finance
    val accounts by vm.query("account", initial = emptyList<Account>()) { f.accounts() }
    val cats by vm.query("category", initial = emptyList<Category>()) { f.categories(CategoryKind.EXPENSE) }
    val purchased = items.filter { it.status == ItemStatus.PURCHASED }
    var total by remember { mutableStateOf(Money.editable(purchased.sumOf { it.actualPriceMinor ?: vm.c.shopping.lineEstimate(it) }.takeIf { it > 0 })) }
    var expense by remember { mutableStateOf(true) }
    var stock by remember { mutableStateOf(true) }
    var accountId by remember { mutableStateOf<String?>(null) }
    var categoryId by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(accounts) { if (accountId == null) accountId = accounts.firstOrNull()?.id }
    LaunchedEffect(cats) { if (categoryId == null) categoryId = Defaults.GROCERIES.firstIn(cats) { it.name }?.id ?: cats.firstOrNull()?.id }
    FormDialog(tr("Cerrar compra", "Finish shopping"), onDismiss, saveLabel = tr("Cerrar", "Finish"), onSave = {
        val minor = if (expense) parseRequiredMoney(total) ?: return@FormDialog tr("Escribe el total pagado.", "Enter the total paid.") else null
        vm.run(null, { onDismiss(); vm.back() }) {
            val r = vm.c.shopping.closeList(list.id, expense, accountId, categoryId, stock, minor)
            vm.say(buildString {
                append(tr("Compra cerrada", "Shopping finished"))
                r.expense?.let { append(tr(" · gasto de ${money(it.amountMinor)}", " · ${money(it.amountMinor)} expense")) }
                if (r.stockedItems > 0) append(" · " + plural(r.stockedItems, tr("producto", "item"), tr("productos", "items")) + tr(" al inventario", " added to inventory"))
            })
        }
        null
    }) {
        Text(plural(purchased.size, tr("producto comprado", "item bought"), tr("productos comprados", "items bought")) + tr(". Los pendientes pasarán a una lista nueva.", ". Pending items will move to a new list."), color = MaterialTheme.colorScheme.onSurfaceVariant)
        SwitchRow(tr("Registrar el gasto", "Record the expense"), expense, { expense = it })
        if (expense) {
            MoneyInput(total, { total = it }, tr("Total pagado (${com.homeos.homeos.core.Money.currency})", "Total paid (${com.homeos.homeos.core.Money.currency})"))
            Dropdown(tr("Cuenta", "Account"), accounts.map { it.id to it.name }, accountId, { accountId = it })
            Dropdown(tr("Categoría", "Category"), cats.map { it.id to it.name }, categoryId, { categoryId = it })
        }
        SwitchRow(tr("Sumar al inventario", "Add to inventory"), stock, { stock = it }, tr("Agrega las cantidades compradas a tus existencias", "Adds the purchased quantities to your stock"))
    }
}

/** Dashboard quick add: puts an item on the default active list. */
@Composable
fun QuickShoppingDialog(vm: HomeViewModel, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf("") }
    var qty by remember { mutableStateOf("1") }
    var unit by remember { mutableStateOf(Qty.DEFAULT_UNIT) }
    FormDialog(tr("Agregar a compras", "Add to shopping"), onDismiss, saveLabel = tr("Agregar", "Add"), onSave = {
        if (name.isBlank()) return@FormDialog tr("Escribe el producto.", "Enter an item.")
        val q = Qty.parse(qty)?.takeIf { it > 0 } ?: return@FormDialog tr("La cantidad no es válida.", "Invalid quantity.")
        vm.run(tr("Agregado a la lista.", "Added to the list."), onDismiss) { val l = vm.c.shopping.defaultList(); vm.c.shopping.addItem(l.id, name, q, unit) }
        null
    }) {
        TextInput(name, { name = it }, tr("Producto", "Item"))
        QtyInput(qty, { qty = it }, unit, { unit = it })
    }
}
