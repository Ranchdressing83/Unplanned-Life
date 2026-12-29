import SwiftUI

struct FinanceSetup: View {
    @ObservedObject var store: FinanceStore
    @State var month: String

    var body: some View {
        List {
            FinanceMonthPicker(month: $month)
            budgets
            bills
            goals
        }
        .lifeListBackground()
        .navigationTitle("Budgets, bills & goals")
        .refreshable { await store.refresh() }
    }

    private var budgets: some View {
        Section("Budgets") {
            ForEach(store.ledger.budgets.filter { [month, "recurring"].contains($0.month) }.sorted { $0.scope < $1.scope }) { budget in
                NavigationLink {
                    FinanceBudgetEditor(store: store, month: month, existing: budget)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent {
                            Text(FinanceMoney.label(budget.cents))
                        } label: {
                            FinanceCategoryLabel(budget.scope, title: budget.scope == "overall" ? "Overall" : nil,
                                                 palette: store.calculator.chartColors)
                        }
                        Text(period(budget.period) + (budget.month == "recurring" ? " · Every month" : ""))
                            .font(.lifeCaption).foregroundStyle(LifeTheme.muted)
                    }
                }
            }
            NavigationLink("Add budget") { FinanceBudgetEditor(store: store, month: month) }
        }
    }

    private var bills: some View {
        Section {
            ForEach(store.ledger.bills.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { bill in
                NavigationLink {
                    FinanceBillEditor(store: store, bill: bill)
                } label: {
                    LabeledContent(bill.name, value: FinanceMoney.label(bill.cents))
                }
                let payment = store.ledger.entries.first { $0.type == "bill" && $0.billId == bill.id && $0.billMonth == month }
                if let payment {
                    NavigationLink("Edit \(bill.name) payment") {
                        FinanceEntryEditor(store: store, entry: payment, existing: true)
                    }
                } else if bill.applies(to: month) {
                    NavigationLink("Record \(bill.name) payment") {
                        FinanceEntryEditor(store: store, entry: FinanceEntry(
                            id: "\(bill.id)_\(month)", type: "bill", cents: bill.cents, billId: bill.id, billMonth: month
                        ))
                    }
                }
            }
            NavigationLink("Add recurring bill") {
                FinanceBillEditor(store: store, bill: FinanceBill(id: UUID().uuidString.lowercased(), startMonth: month))
            }
        } header: {
            Text("Recurring bills")
        } footer: {
            Text("Monthly bills count toward the overall budget. Payments stay out of individual category totals.")
        }
    }

    private var goals: some View {
        Section("Annual goals") {
            let year = String(month.prefix(4))
            ForEach(["savings", "investing"], id: \.self) { key in
                let goal = store.ledger.goals.first { $0.kind == key && $0.year == year }
                let title = key == "savings" ? "Cash savings" : "Personal investing"
                NavigationLink {
                    FinanceGoalEditor(store: store, year: year, kind: key, goal: goal)
                } label: {
                    LabeledContent(title, value: goal.map { FinanceMoney.label($0.cents) } ?? "Set target")
                }
            }
        }
    }

    private func period(_ key: String) -> String {
        switch key {
        case "H1": return "First half"
        case "H2": return "Second half"
        default: return "Whole month"
        }
    }
}

private struct FinanceBudgetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: FinanceStore
    let month: String
    var existing: FinanceBudget? = nil
    @State private var scope = "overall"
    @State private var period = "month"
    @State private var recurring = false
    @State private var amount = ""

    var body: some View {
        Form {
            Section {
                FinanceScopePicker(title: "Applies to", scopes: store.calculator.scopes, selection: $scope, palette: store.calculator.chartColors)
                Picker("Period", selection: $period) {
                    Text("Whole month").tag("month")
                    Text("First half").tag("H1")
                    Text("Second half").tag("H2")
                }
                Toggle("Apply every month", isOn: $recurring)
            }.disabled(existing != nil)
            Section {
                FinanceAmountField(title: "Budget amount", amount: $amount)
                FinanceSubmit(title: "Save budget", disabled: FinanceMoney.cents(amount) == nil) {
                    guard let cents = FinanceMoney.cents(amount),
                          let index = store.calculator.scopes.firstIndex(of: scope) else { return }
                    let date = recurring ? "recurring" : month
                    let result = FinanceBudget(id: existing?.id ?? "\(index)_\(period)_\(date)", scope: scope,
                                               period: period, month: date, cents: cents)
                    try await store.save(result)
                    dismiss()
                }
                if let existing {
                    FinanceSubmit(title: "Delete budget", destructive: true) {
                        try await store.save(existing, deleting: true)
                        dismiss()
                    }
                }
            }
        }
        .lifeListBackground()
        .navigationTitle(existing == nil ? "Add budget" : "Edit budget")
        .onAppear {
            if let existing {
                scope = existing.scope
                period = existing.period
                recurring = existing.month == "recurring"
                amount = FinanceMoney.input(existing.cents)
            }
        }
    }
}

private struct FinanceBillEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: FinanceStore
    @State var bill: FinanceBill
    @State private var amount = ""
    @State private var hasEnd = false

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $bill.name)
                FinanceAmountField(title: "Expected amount", amount: $amount)
                Stepper("Due day · \(bill.dueDay)", value: $bill.dueDay, in: 1...31)
            }
            Section("First month") { FinanceMonthPicker(month: $bill.startMonth) }
            Section {
                Toggle("Set a last month", isOn: $hasEnd)
                    .onChange(of: hasEnd) { selected in
                        if selected && bill.endMonth.isEmpty { bill.endMonth = max(bill.startMonth, FinanceDates.currentMonth) }
                    }
                if hasEnd { FinanceMonthPicker(month: $bill.endMonth) }
            } footer: {
                if hasEnd && bill.endMonth < bill.startMonth { Text("The last month must be on or after the first month.") }
            }
            FinanceSubmit(title: "Save bill", disabled: !valid) {
                guard let cents = FinanceMoney.cents(amount) else { return }
                var result = bill
                result.cents = cents
                result.name = bill.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !hasEnd { result.endMonth = "" }
                try await store.save(result)
                dismiss()
            }
        }
        .lifeListBackground()
        .navigationTitle(bill.cents > 0 ? "Edit recurring bill" : "Add recurring bill")
        .onAppear {
            if amount.isEmpty && bill.cents > 0 { amount = FinanceMoney.input(bill.cents) }
            hasEnd = !bill.endMonth.isEmpty
        }
    }

    private var valid: Bool {
        let name = bill.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...80).contains(name.count) && FinanceMoney.cents(amount) != nil &&
            (!hasEnd || bill.endMonth >= bill.startMonth)
    }
}

private struct FinanceGoalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: FinanceStore
    let year: String
    let kind: String
    let goal: FinanceGoal?
    @State private var amount = ""

    var body: some View {
        Form {
            LabeledContent("Calendar year", value: year)
            FinanceAmountField(title: "Target", amount: $amount)
            Section {
                FinanceSubmit(title: "Save target", disabled: FinanceMoney.cents(amount) == nil) {
                    guard let cents = FinanceMoney.cents(amount) else { return }
                    try await store.save(FinanceGoal(id: "\(year)_\(kind)", year: year, kind: kind, cents: cents))
                    dismiss()
                }
                if let goal {
                    FinanceSubmit(title: "Remove target", destructive: true) {
                        try await store.save(goal, deleting: true)
                        dismiss()
                    }
                }
            } footer: {
                Text(kind == "savings" ? "Counts recorded cash savings contributions." : "Counts recorded brokerage contributions.")
            }
        }
        .lifeListBackground()
        .navigationTitle(kind == "savings" ? "Cash savings" : "Personal investing")
        .onAppear { if let goal { amount = FinanceMoney.input(goal.cents) } }
    }
}
