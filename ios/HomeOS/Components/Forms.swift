import SwiftUI
import HomeOSKit

// MARK: - Form sheet

/// Modal form (Android's FormDialog) presented with `.sheet`. `onSave` returns an error message, or nil to close.
///
///     .sheet(item: $editing) { item in
///         FormSheet(tr("Editar", "Edit"), onSave: { save(item) }) { TextInput(tr("Nombre", "Name"), text: $name) }
///     }
struct FormSheet<Content: View>: View {
    let title: String
    var saveLabel: String = tr("Guardar", "Save")
    let onSave: () -> String?
    var onDelete: (() -> Void)?
    @ViewBuilder var content: () -> Content

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var error: String?
    @State private var errorTick = 0

    init(_ title: String, saveLabel: String = tr("Guardar", "Save"), onSave: @escaping () -> String?,
         onDelete: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.saveLabel = saveLabel; self.onSave = onSave; self.onDelete = onDelete; self.content = content
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    content()
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(palette.error)
                            .transition(.rise)
                            .accessibilityIdentifier("form.error")
                    }
                    if let onDelete {
                        Button(role: .destructive) {
                            onDelete()
                            dismiss()
                        } label: {
                            Text(tr("Eliminar", "Delete")).frame(maxWidth: .infinity).frame(height: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(palette.error)
                        .padding(.top, 8)
                    }
                }
                .padding(20)
                .motion(value: error)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(palette.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveLabel) {
                        let result = onSave()
                        Motion.animate { error = result }
                        if result == nil { dismiss() } else { errorTick += 1 }
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("form.save")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .presentationBackground(palette.background)
        .sensoryFeedback(.error, trigger: errorTick)
    }
}

// MARK: - Fields

/// Label above an outlined box, shared by every input.
struct FieldBox<Content: View>: View {
    let label: String
    var focused: Bool = false
    @ViewBuilder var content: () -> Content
    @Environment(\.palette) private var palette

    init(_ label: String, focused: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.label = label; self.focused = focused; self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.footnote.weight(.medium))
                .foregroundStyle(focused ? palette.accent : palette.textMuted)
            HStack(spacing: 8) { content() }
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(focused ? palette.accent : palette.outline, lineWidth: focused ? 1.5 : 1))
        }
        .animation(Motion.quick, value: focused)
    }
}

/// Text input (single line by default; `multiline: true` grows up to 6 lines).
struct TextInput: View {
    let label: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var multiline: Bool = false
    var placeholder: String = ""
    var identifier: String?
    @FocusState private var focused: Bool

    init(_ label: String, text: Binding<String>, keyboard: UIKeyboardType = .default, multiline: Bool = false,
         placeholder: String = "", identifier: String? = nil) {
        self.label = label; self._text = text; self.keyboard = keyboard; self.multiline = multiline
        self.placeholder = placeholder; self.identifier = identifier
    }

    var body: some View {
        FieldBox(label, focused: focused) {
            Group {
                if multiline {
                    TextField(placeholder, text: $text, axis: .vertical).lineLimit(2...6).padding(.vertical, 12)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .keyboardType(keyboard)
            .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
            .autocorrectionDisabled(keyboard == .emailAddress)
            .focused($focused)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier ?? label)
        }
    }
}

/// Amount input; parse with `Money.parse`. Default label "Amount (COP)".
struct MoneyField: View {
    let label: String
    @Binding var text: String

    init(_ label: String = tr("Valor (\(Money.currency))", "Amount (\(Money.currency))"), text: Binding<String>) {
        self.label = label; self._text = text
    }

    var body: some View {
        TextInput(label, text: $text, keyboard: .decimalPad, placeholder: Money.currency == "USD" ? "0.00" : "0")
    }
}

/// Digits-only input.
struct NumberField: View {
    let label: String
    @Binding var text: String
    init(_ label: String, text: Binding<String>) { self.label = label; self._text = text }
    var body: some View {
        TextInput(label, text: Binding(get: { text }, set: { text = $0.filter(\.isNumber) }), keyboard: .numberPad)
    }
}

/// Quantity + unit (units from `Qty.units`, shown with `Qty.unitLabel`).
struct QtyField: View {
    @Binding var qty: String
    @Binding var unit: String
    var label: String = tr("Cantidad", "Quantity")

    init(qty: Binding<String>, unit: Binding<String>, label: String = tr("Cantidad", "Quantity")) {
        self._qty = qty; self._unit = unit; self.label = label
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextInput(label, text: Binding(get: { qty }, set: { new in qty = new.filter { c in c.isNumber || c == "," || c == "." } }),
                      keyboard: .decimalPad)
            Dropdown(tr("Unidad", "Unit"), options: unitOptions, selection: $unit)
        }
    }

    private var unitOptions: [(String, String)] {
        var codes = Qty.units
        if !codes.contains(unit) { codes.append(unit) }
        return codes.map { ($0, Qty.unitLabel($0)) }
    }
}

/// Optional calendar date. Shows "Dec 6, 2026"; tapping opens a graphical picker; `clearable` adds a clear button.
struct DateField: View {
    let label: String
    @Binding var date: LocalDate?
    var clearable: Bool = true
    @State private var open = false
    @Environment(\.palette) private var palette

    init(_ label: String, date: Binding<LocalDate?>, clearable: Bool = true) {
        self.label = label; self._date = date; self.clearable = clearable
    }

    var body: some View {
        FieldBox(label, focused: open) {
            Button { open = true } label: {
                HStack {
                    Text(date.map { Dates.show($0) } ?? "")
                        .foregroundStyle(palette.text)
                        .contentTransition(.numericText())
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(date.map { Dates.show($0) } ?? "")
            if clearable, date != nil {
                Button { Motion.animate { date = nil } } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(palette.textMuted)
                    .accessibilityLabel(tr("Quitar fecha", "Clear date"))
                    .transition(.scale.combined(with: .opacity))
            }
            Button { open = true } label: { Image(systemName: "calendar") }
                .foregroundStyle(palette.accent)
                .accessibilityLabel(tr("Elegir fecha", "Pick date"))
        }
        .motion(value: date)
        .sheet(isPresented: $open) {
            DatePickerSheet(initial: date ?? Dates.today()) { picked in date = picked }
        }
    }
}

private struct DatePickerSheet: View {
    let initial: LocalDate
    let onPick: (LocalDate) -> Void
    @State private var value = Date()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            DatePicker("", selection: $value, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .environment(\.locale, I18n.locale)
                .padding(.horizontal)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar", "Cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Aceptar", "OK")) { onPick(LocalDate.fromPicker(value)); dismiss() }.fontWeight(.semibold)
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(palette.background)
        .onAppear { value = initial.pickerDate }
    }
}

extension LocalDate {
    /// Noon of this date in the device calendar (for `DatePicker`).
    var pickerDate: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }
    static func fromPicker(_ date: Date) -> LocalDate {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return LocalDate(c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }
}

/// Optional wall-clock time (Android's "Time (HH:MM, optional)").
struct TimeField: View {
    let label: String
    @Binding var time: LocalTime?
    @Environment(\.palette) private var palette

    init(_ label: String = tr("Hora (opcional)", "Time (optional)"), time: Binding<LocalTime?>) {
        self.label = label; self._time = time
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: {
                let t = time ?? LocalTime(9, 0)
                return Calendar.current.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                time = LocalTime(c.hour ?? 0, c.minute ?? 0)
            })
    }

    var body: some View {
        FieldBox(label) {
            if time != nil {
                DatePicker("", selection: dateBinding, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .environment(\.locale, I18n.locale)
                    .transition(.opacity)
                Spacer()
                Button { Motion.animate { time = nil } } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(palette.textMuted)
                    .accessibilityLabel(tr("Quitar hora", "Clear time"))
            } else {
                Button { Motion.animate { time = LocalTime(9, 0) } } label: {
                    Label(tr("Añadir hora", "Add time"), systemImage: "clock")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .foregroundStyle(palette.accent)
            }
        }
    }
}

/// Menu picker inside a field box: `Dropdown(tr("Cuenta", "Account"), options: accounts.map { ($0.id, $0.name) }, selection: $accountId)`.
struct Dropdown<Value: Hashable>: View {
    let label: String
    let options: [(Value, String)]
    @Binding var selection: Value
    @Environment(\.palette) private var palette

    init(_ label: String, options: [(Value, String)], selection: Binding<Value>) {
        self.label = label; self.options = options; self._selection = selection
    }

    var body: some View {
        FieldBox(label) {
            Menu {
                ForEach(options.indices, id: \.self) { i in
                    Button {
                        selection = options[i].0
                    } label: {
                        if options[i].0 == selection { Label(options[i].1, systemImage: "checkmark") } else { Text(options[i].1) }
                    }
                }
            } label: {
                HStack {
                    Text(options.first { $0.0 == selection }?.1 ?? "")
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.textMuted)
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(label)
            .sensoryFeedback(.selection, trigger: selection)
        }
    }
}

/// Recurrence presets. Monthly rules are pinned to the anchor's day (31st → 28th → 28th… never drifts).
struct RecurrencePicker: View {
    let label: String
    @Binding var rule: String?
    var anchor: LocalDate?
    var allowNone: Bool = true

    init(_ label: String = tr("Repetición", "Repeat"), rule: Binding<String?>, anchor: LocalDate?, allowNone: Bool = true) {
        self.label = label; self._rule = rule; self.anchor = anchor; self.allowNone = allowNone
    }

    /// The rule without BYMONTHDAY, used to match presets.
    private var base: String? {
        rule.map { $0.split(separator: ";").filter { !$0.hasPrefix("BYMONTHDAY") }.joined(separator: ";") }
    }

    private var options: [(String?, String)] {
        var list: [(String?, String)] = Recurrence.presets.filter { allowNone || $0.rule != nil }.map { ($0.rule, $0.label) }
        if let base, !list.contains(where: { $0.0 == base }) { list.append((base, Recurrence.describe(rule))) }
        return list
    }

    var body: some View {
        Dropdown(label, options: options, selection: Binding(get: { base }, set: { rule = RecurrencePicker.pin($0, anchor) }))
    }

    /// Pins monthly rules to the anchor's day of month; strips BYMONTHDAY from other frequencies.
    static func pin(_ rule: String?, _ anchor: LocalDate?) -> String? {
        guard let rule else { return nil }
        guard var r = Recurrence.parse(rule) else { return rule }
        r.byMonthDay = (r.freq == .MONTHLY && anchor != nil) ? anchor?.day : nil
        return r.toRule()
    }
}

/// Toggle row with optional detail text.
struct SwitchRow: View {
    let text: String
    var detail: String?
    @Binding var isOn: Bool
    @Environment(\.palette) private var palette

    init(_ text: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.text = text; self.detail = detail; self._isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                if let detail { Text(detail).font(.footnote).foregroundStyle(palette.textMuted) }
            }
        }
        .tint(palette.accent)
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

// MARK: - Parsing helpers for forms (same as Android)

/// Positive amount or nil.
func parseRequiredMoney(_ text: String) -> Int64? { Money.parse(text).flatMap { $0 > 0 ? $0 : nil } }
/// Nil for blank input, otherwise the parsed amount (nil if invalid).
func moneyOrNil(_ text: String) -> Int64? { text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Money.parse(text) }
/// Formats minor units with the household currency.
func money(_ minor: Int64) -> String { Money.format(minor) }
