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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.homeos.homeos.core.Dates
import com.homeos.homeos.core.Qty
import com.homeos.homeos.data.service.StockRow
import com.homeos.homeos.domain.*
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.components.*
import com.homeos.homeos.presentation.query

@Composable
fun InventoryScreen(vm: HomeViewModel) {
    val inv = vm.c.inventory
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var filter by rememberSaveable { mutableStateOf("") }
    val stock by vm.query(*inv.tables, initial = emptyList<StockRow>()) { inv.stock() }
    val locations by vm.query("storage_location", initial = emptyList<StorageLocation>()) { inv.locations() }
    val products by vm.query("product", initial = emptyList<Product>()) { inv.products() }
    var editing by remember { mutableStateOf<StockRow?>(null) }
    var adding by remember { mutableStateOf(false) }
    var editLocation by remember { mutableStateOf<StorageLocation?>(null) }
    var newLocation by remember { mutableStateOf(false) }
    var editProduct by remember { mutableStateOf<Product?>(null) }

    ScreenScaffold(tr("Inventario", "Inventory"), onBack = vm.backAction, fab = {
        when (tab) { 0, 1 -> AddFab(tr("Existencia", "Stock")) { adding = true }; 2 -> AddFab(tr("Ubicación", "Location")) { newLocation = true } }
    }) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            Tabs(listOf(tr("Existencias", "Stock"), tr("Alertas", "Alerts"), tr("Ubicaciones", "Locations"), tr("Productos", "Products")), tab) { tab = it }
            when (tab) {
                0 -> LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    item { OutlinedTextField(filter, { filter = it }, label = { Text(tr("Buscar", "Search")) }, leadingIcon = { Icon(Icons.Filled.Search, null) }, singleLine = true, modifier = Modifier.fillMaxWidth()) }
                    val rows = stock.filter { filter.isBlank() || it.product.name.contains(filter, true) }
                    if (rows.isEmpty()) item { EmptyState(Icons.Filled.Inventory2, tr("Sin existencias", "No stock"), tr("Registra productos con cantidad, mínimo deseado y vencimiento. Las compras cerradas también se suman aquí.", "Track items with quantity, minimum and expiry date. Finished shopping trips are added here too.")) }
                    rows.groupBy { it.location?.name ?: tr("Sin ubicación", "No location") }.forEach { (loc, group) ->
                        item { SectionTitle(loc) }
                        items(group, key = { it.item.id }) { r -> StockItemRow(vm, r) { editing = r } }
                    }
                }
                1 -> LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val low = stock.filter { it.low }
                    val expiring = stock.filter { it.expiresSoon && it.item.quantityMilli > 0 }.sortedBy { it.item.expiresOn }
                    item {
                        SectionTitle(tr("Bajo inventario (${low.size})", "Running low (${low.size})"), action = {
                            if (low.isNotEmpty()) TextButton(onClick = {
                                vm.run(null) { val l = vm.c.shopping.defaultList(); val n = vm.c.shopping.addLowStock(l.id, low); vm.say(if (n == 0) tr("Ya estaban en la lista.", "Already on the list.") else plural(n, tr("producto agregado", "item added"), tr("productos agregados", "items added")) + tr(" a “${l.name}”.", " to “${l.name}”.")) }
                            }) { Text(tr("Agregar a compras", "Add to shopping")) }
                        })
                    }
                    if (low.isEmpty()) item { Text(tr("Nada por debajo del mínimo.", "Nothing below minimum."), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    items(low, key = { "l" + it.item.id }) { r -> StockItemRow(vm, r) { editing = r } }
                    item { SectionTitle(tr("Vencen en 7 días o menos (${expiring.size})", "Expiring within 7 days (${expiring.size})")) }
                    if (expiring.isEmpty()) item { Text(tr("Nada próximo a vencer.", "Nothing expiring soon."), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    items(expiring, key = { "e" + it.item.id }) { r -> StockItemRow(vm, r) { editing = r } }
                }
                2 -> LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    items(locations, key = { it.id }) { l -> ListRow(l.name, stock.count { it.location?.id == l.id }.let { n -> tr("$n existencias", "$n items") }, onClick = { editLocation = l }) }
                }
                3 -> LazyColumn(contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (products.isEmpty()) item { Text(tr("El catálogo se llena al agregar existencias, compras o recetas.", "The catalog fills up as you add stock, shopping items or recipes."), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    items(products, key = { it.id }) { p -> ListRow(p.name, listOfNotNull(p.category, tr("Unidad: ${Qty.unitLabel(p.defaultUnit)}", "Unit: ${Qty.unitLabel(p.defaultUnit)}"), p.barcode).joinToString(" · "), onClick = { editProduct = p }) }
                }
            }
        }
    }
    if (adding) StockDialog(vm, null, locations) { adding = false }
    editing?.let { StockDialog(vm, it, locations) { editing = null } }
    if (newLocation) LocationDialog(vm, null) { newLocation = false }
    editLocation?.let { LocationDialog(vm, it) { editLocation = null } }
    editProduct?.let { ProductDialog(vm, it) { editProduct = null } }
}

@Composable
private fun StockItemRow(vm: HomeViewModel, r: StockRow, onClick: () -> Unit) {
    val step = if (r.item.unit in listOf("g", "ml")) 100_000L else 1000L
    ListRow(
        r.product.name,
        listOfNotNull(r.item.minQuantityMilli?.let { tr("Mín. ${Qty.format(it)}", "Min. ${Qty.format(it)}") },
            r.item.expiresOn?.let { (if (r.expired) tr("Venció ", "Expired ") else tr("Vence ", "Expires ")) + Dates.showIso(it) }).joinToString(" · "),
        trailing = "${Qty.format(r.item.quantityMilli)} ${Qty.unitLabel(r.item.unit)}",
        trailingColor = if (r.low) StatusColors.warning else null,
        dot = when { r.expired -> StatusColors.danger; r.low || r.expiresSoon -> StatusColors.warning; else -> StatusColors.success },
        onClick = onClick,
        actions = {
            IconButton(onClick = { vm.run(null) { vm.c.inventory.adjust(r.item.id, -step, MovementReason.CONSUME) } }) { Icon(Icons.Filled.Remove, tr("Consumir", "Use")) }
            IconButton(onClick = { vm.run(null) { vm.c.inventory.adjust(r.item.id, step, MovementReason.ADJUST) } }) { Icon(Icons.Filled.Add, tr("Sumar", "Add")) }
        },
    )
}

@Composable
private fun StockDialog(vm: HomeViewModel, existing: StockRow?, locations: List<StorageLocation>, onDismiss: () -> Unit) {
    val inv = vm.c.inventory
    var name by remember { mutableStateOf(existing?.product?.name.orEmpty()) }
    var qty by remember { mutableStateOf(Qty.format(existing?.item?.quantityMilli ?: 1000)) }
    var unit by remember { mutableStateOf(existing?.item?.unit ?: Qty.DEFAULT_UNIT) }
    var min by remember { mutableStateOf(existing?.item?.minQuantityMilli?.let(Qty::format).orEmpty()) }
    var expires by remember { mutableStateOf(Dates.parseIso(existing?.item?.expiresOn)) }
    var locationId by remember { mutableStateOf(existing?.item?.locationId ?: Defaults.PANTRY.firstIn(locations) { it.name }?.id) }
    var discard by remember { mutableStateOf(false) }
    FormDialog(if (existing == null) tr("Nueva existencia", "New stock item") else existing.product.name, onDismiss,
        onDelete = existing?.let { { vm.run(tr("Existencia eliminada.", "Stock item deleted."), onDismiss) { inv.deleteItem(it.item.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe el producto.", "Enter an item.")
            val q = Qty.parse(qty) ?: return@FormDialog tr("La cantidad no es válida.", "Invalid quantity.")
            val m = if (min.isBlank()) null else Qty.parse(min) ?: return@FormDialog tr("El mínimo no es válido.", "Invalid minimum.")
            vm.run(tr("Inventario actualizado.", "Inventory updated."), onDismiss) {
                val product = inv.productNamed(name, unit)
                val item = (existing?.item ?: InventoryItem(householdId = vm.c.store.hid, productId = product.id))
                    .copy(productId = product.id, quantityMilli = q, unit = unit, minQuantityMilli = m, expiresOn = expires?.toString(), locationId = locationId)
                inv.saveItem(item)
            }
            null
        }) {
        TextInput(name, { name = it }, tr("Producto", "Item"))
        QtyInput(qty, { qty = it }, unit, { unit = it })
        TextInput(min, { min = it.filter { c -> c.isDigit() || c == ',' || c == '.' } }, tr("Mínimo deseado (alerta de bajo inventario)", "Minimum (low-stock alert)"), keyboard = androidx.compose.ui.text.input.KeyboardType.Decimal)
        DateInput(expires, { expires = it }, tr("Vence el (opcional)", "Expires on (optional)"))
        Dropdown(tr("Ubicación", "Location"), listOf<Pair<String?, String>>(null to tr("Sin ubicación", "No location")) + locations.map { it.id to it.name }, locationId, { locationId = it })
        if (existing != null && existing.item.quantityMilli > 0) {
            TextButton(onClick = { discard = true }) { Text(tr("Desechar todo (vencido o dañado)", "Discard all (expired or damaged)")) }
            if (discard) ConfirmDialog(tr("Desechar", "Discard"), tr("Se registrará la salida de ${Qty.format(existing.item.quantityMilli)} ${Qty.unitLabel(existing.item.unit)}.", "${Qty.format(existing.item.quantityMilli)} ${Qty.unitLabel(existing.item.unit)} will be logged as discarded."), tr("Desechar", "Discard"), { discard = false }) {
                vm.run(tr("Registrado como desechado.", "Logged as discarded."), onDismiss) { inv.adjust(existing.item.id, -existing.item.quantityMilli, if (existing.expired) MovementReason.EXPIRED else MovementReason.DISCARD) }
            }
        }
    }
}

@Composable
private fun LocationDialog(vm: HomeViewModel, existing: StorageLocation?, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing?.name.orEmpty()) }
    FormDialog(if (existing == null) tr("Nueva ubicación", "New location") else tr("Editar ubicación", "Edit location"), onDismiss,
        onDelete = existing?.let { { vm.run(tr("Ubicación eliminada.", "Location deleted."), onDismiss) { vm.c.inventory.deleteLocation(it.id) } } },
        onSave = {
            if (name.isBlank()) return@FormDialog tr("Escribe un nombre.", "Enter a name.")
            vm.run(null, onDismiss) { vm.c.inventory.saveLocation((existing ?: StorageLocation(householdId = vm.c.store.hid, name = name, sortOrder = 50)).copy(name = name.trim())) }
            null
        }) { TextInput(name, { name = it }, tr("Nombre (Nevera, Despensa, Baño…)", "Name (Fridge, Pantry, Bathroom…)")) }
}

@Composable
private fun ProductDialog(vm: HomeViewModel, existing: Product, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(existing.name) }
    var unit by remember { mutableStateOf(existing.defaultUnit) }
    var category by remember { mutableStateOf(existing.category.orEmpty()) }
    var barcode by remember { mutableStateOf(existing.barcode.orEmpty()) }
    FormDialog(tr("Producto", "Product"), onDismiss, onSave = {
        if (name.isBlank()) return@FormDialog tr("Escribe un nombre.", "Enter a name.")
        vm.run(tr("Producto guardado.", "Product saved."), onDismiss) { vm.c.inventory.saveProduct(existing.copy(name = name, defaultUnit = unit, category = category.ifBlank { null }, barcode = barcode.ifBlank { null })) }
        null
    }) {
        TextInput(name, { name = it }, tr("Nombre", "Name"))
        Dropdown(tr("Unidad por defecto", "Default unit"), Qty.UNITS.map { it to Qty.unitLabel(it) }.let { if (unit in Qty.UNITS) it else it + (unit to Qty.unitLabel(unit)) }, unit, { unit = it })
        TextInput(category, { category = it }, tr("Categoría (Lácteos, Aseo…)", "Category (Dairy, Cleaning…)"))
        TextInput(barcode, { barcode = it }, tr("Código de barras (opcional)", "Barcode (optional)"))
    }
}
