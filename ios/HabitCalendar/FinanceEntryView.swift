import SwiftUI

struct FinanceActivity: View {
    @ObservedObject var store: FinanceStore
    @State var month: String

    var body: some View {
        List {
            FinanceMonthPicker(month: $month)
            let records = store.ledger.entries.filter { $0.day.hasPrefix(month + "-") }
                .sorted { $0.day > $1.day || ($0.day == $1.day && $0.id > $1.id) }
            if records.isEmpty { Text("No transactions this month.").foregroundStyle(.secondary) }
            ForEach(records) { entry in
                NavigationLink {
                    FinanceEntryEditor(store: store, entry: entry, existing: true)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent {
                            Text(FinanceMoney.label(entry.cents))
                        } label: {
                            FinanceCategoryLabel(entry.type == "bill" ? "Recurring bills" : entry.category,
                                                 title: label(entry), palette: store.calculator.chartColors)
                        }
                        Text(entry.day + (entry.note.isEmpty ? "" : " · " + entry.note))
                            .font(.lifeCaption).foregroundStyle(LifeTheme.muted)
                    }
                }
            }
        }
        .lifeListBackground()
        .navigationTitle("Transactions")
        .refreshable { await store.refresh() }
    }

    private func label(_ entry: FinanceEntry) -> String {
        switch entry.type {
        case "income": return "Income"
        case "bill": return store.ledger.bills.first(where: { $0.id == entry.billId })?.name ?? "Recurring bill"
        default: return entry.category
        }
    }
}

struct FinanceEntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: FinanceStore
    @State var entry: FinanceEntry
    var existing = false
    @State private var amount = ""
    @State private var savingEntry = false
    @State private var entryMessage: String?
    @State private var savedAnother = false
    @FocusState private var amountFocused: Bool

    var body: some View {
        Form {
            Section {
                if entry.type != "bill" {
                    Picker("Type", selection: $entry.type) {
                        Text("Expense").tag("expense")
                        Text("Income").tag("income")
                    }
                    if entry.type != "income" {
                        Picker(selection: $entry.category) {
                            ForEach(store.calculator.categories, id: \.self) { category in
                                FinanceCategoryLabel(category, palette: store.calculator.chartColors).tag(category)
                            }
                        } label: {
                            FinanceCategoryLabel(entry.category, title: "Category", palette: store.calculator.chartColors)
                        }
                    }
                } else {
                    LabeledContent("Bill", value: store.ledger.bills.first { $0.id == entry.billId }?.name ?? "Recurring bill")
                    LabeledContent("Bill month", value: FinanceDates.label(entry.billMonth))
                }
                LabeledContent("Amount") {
                    TextField("0.00", text: $amount)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Amount in US dollars")
                        .focused($amountFocused)
                }
                DatePicker("Date", selection: Binding(
                    get: { EasternTime.date(entry.day) ?? .now },
                    set: { entry.day = EasternTime.key($0) }
                ), in: ...Date.now, displayedComponents: .date)
                .environment(\.timeZone, EasternTime.calendar.timeZone)
                TextField("Note (optional)", text: $entry.note)
            }.disabled(savingEntry)
            Section {
                Button("Save transaction") { save(addAnother: false) }
                    .disabled(!valid || savingEntry)
                if !existing && entry.type == "expense" {
                    Button("Save & add another") { save(addAnother: true) }
                        .disabled(!valid || savingEntry)
                }
                if savingEntry { ProgressView("Saving…") }
                if let entryMessage {
                    Text(entryMessage).font(.footnote).foregroundStyle(savedAnother ? LifeTheme.muted : .red)
                }
                if existing {
                    FinanceSubmit(title: "Delete transaction", destructive: true) {
                        try await store.save(entry, deleting: true)
                        dismiss()
                    }.disabled(savingEntry)
                }
            }
        }
        .interactiveDismissDisabled(savingEntry)
        .lifeListBackground()
        .navigationTitle(existing ? "Edit transaction" : entry.type == "bill" ? "Record bill payment" : "Log expense")
        .onAppear {
            if amount.isEmpty && entry.cents > 0 { amount = FinanceMoney.input(entry.cents) }
        }
        .onChange(of: savingEntry) { saving in
            if !saving && savedAnother { amountFocused = true }
        }
    }

    private func save(addAnother: Bool) {
        guard !savingEntry, valid, let cents = FinanceMoney.cents(amount) else { return }
        var record = entry
        record.cents = cents
        record.note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if record.type != "expense" { record.category = "" }
        savingEntry = true
        savedAnother = false
        entryMessage = nil
        Task {
            defer { savingEntry = false }
            do {
                try await store.save(record)
                if addAnother {
                    entry = record.nextExpense()
                    amount = ""
                    savedAnother = true
                    entryMessage = "Saved."
                } else {
                    dismiss()
                }
            } catch {
                entryMessage = error.localizedDescription
            }
        }
    }

    private var valid: Bool {
        FinanceMoney.cents(amount) != nil && entry.note.count <= 160 &&
            (entry.type != "expense" || store.calculator.categories.contains(entry.category))
    }
}

struct FinanceAmountField: View {
    let title: String
    @Binding var amount: String

    var body: some View {
        LabeledContent(title) {
            TextField("0.00", text: $amount)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(title + " in US dollars")
        }
    }
}
