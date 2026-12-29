import SwiftUI

struct FinanceView: View {
    @EnvironmentObject private var app: AppStore
    var quickEntry = false

    var body: some View {
        if app.usingPi {
            VStack(spacing: 10) {
                Label("Finance needs your Firebase sign-in", systemImage: "wallet.pass")
                    .font(.lifeHeading)
                Text("Sign in with your Unplanned Life account to reach your shared ledger.")
                    .foregroundStyle(LifeTheme.muted)
                Button("Switch to Firebase sign-in") { app.returnToSignIn() }
                    .buttonStyle(.borderedProminent)
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LifeTheme.background)
        } else if quickEntry {
            FinanceEntryEditor(store: app.finance, entry: FinanceEntry(
                id: UUID().uuidString.lowercased(), category: app.finance.calculator.categories.first ?? ""
            ))
        } else {
            NavigationStack {
                FinanceDashboard(store: app.finance)
            }
        }
    }
}

private struct FinanceDashboard: View {
    @ObservedObject var store: FinanceStore
    @State private var month = FinanceDates.currentMonth
    @State private var filter = "overall"
    @State private var logging = false

    var body: some View {
        List {
            Section {
                FinanceMonthPicker(month: $month)
                FinanceScopePicker(title: "Compare", scopes: store.calculator.scopes, selection: $filter, palette: store.calculator.chartColors)
            }
            if store.updated != nil {
                Section {
                    NavigationLink {
                        FinanceCoverageEditor(store: store)
                    } label: {
                        Label(FinanceDates.enteredThroughLabel(store.enteredThrough), systemImage: "calendar.badge.checkmark")
                    }
                    NavigationLink {
                        FinanceInsightsView(store: store, month: month)
                    } label: {
                        Label("Charts & insights", systemImage: "chart.pie")
                    }
                }
            }
            if let refreshed = store.updated {
                if let summary = store.calculator.summary(store.ledger, month: month, today: EasternTime.today) {
                    overview(summary, updated: refreshed)
                    comparison(summary)
                    goals(summary)
                } else {
                    Section { Text("Finance calculations are unavailable.") }
                }
            } else if store.loading || store.error == nil {
                ProgressView("Loading your ledger…")
            }
            if let issue = store.error {
                Section {
                    Text(issue).foregroundStyle(.secondary)
                    Button("Retry") { Task { await store.refresh() } }
                }
            }
            Section("Manage") {
                NavigationLink {
                    FinanceActivity(store: store, month: month)
                } label: { Label("Transactions", systemImage: "list.bullet.rectangle") }
                NavigationLink {
                    FinanceSetup(store: store, month: month)
                } label: { Label("Budgets, bills & goals", systemImage: "slider.horizontal.3") }
                if store.updated != nil {
                    NavigationLink {
                        FinanceWallEditor(store: store)
                    } label: { Label("Pi controls", systemImage: "display") }
                }
            }
        }
        .lifeListBackground()
        .navigationTitle("Finance")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { logging = true } label: { Label("Log expense", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $logging) {
            NavigationStack {
                FinanceEntryEditor(store: store, entry: FinanceEntry(
                    id: UUID().uuidString.lowercased(), category: store.calculator.categories.first ?? ""
                ))
            }
        }
        .refreshable { await store.refresh() }
        .task {
            while !Task.isCancelled {
                await store.refresh()
                do { try await Task.sleep(for: .seconds(45)) } catch { return }
            }
        }
    }

    private func overview(_ summary: FinanceSummary, updated: Date) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Overall budget used")
                    .font(.lifeLabel)
                    .foregroundStyle(LifeTheme.forestDetail)
                Text(FinanceMoney.label(summary.overall))
                    .font(.lifeNumber(28, relativeTo: .title))
                    .foregroundStyle(LifeTheme.onForest)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            .listRowBackground(LifeTheme.forest)
            if let limit = summary.budget {
                LabeledContent(limit.recurring ? "Recurring budget" : "Overall budget", value: FinanceMoney.label(limit.cents))
                LabeledContent("Budget left", value: FinanceMoney.label(limit.cents - summary.overall))
                LabeledContent("Left after unpaid bills", value: FinanceMoney.label(limit.cents - summary.overall - summary.upcoming))
            } else {
                Text("No overall budget set").foregroundStyle(.secondary)
            }
            LabeledContent("Recurring bills paid", value: FinanceMoney.label(summary.paidBills))
            LabeledContent("Recurring bills unpaid", value: FinanceMoney.label(summary.upcoming))
            LabeledContent("Cash remaining", value: FinanceMoney.label(summary.cash))
        } header: {
            Text(FinanceDates.label(month))
        } footer: {
            Text(month == FinanceDates.currentMonth
                 ? "Current month through your latest entries. Synced \(updated.formatted(date: .abbreviated, time: .shortened))."
                 : "Synced \(updated.formatted(date: .abbreviated, time: .shortened)).")
        }
    }

    private func comparison(_ current: FinanceSummary) -> some View {
        let available = [-1, -2].map { FinanceDates.offset(month, by: $0) }.filter { $0 >= current.firstMonth }
        let rows: [String] = if filter == "overall" {
            ["overall", "Lifestyle", "Essentials", "Wealth", "Other"]
        } else {
            [filter] + (store.calculator.groups[filter] ?? [])
        }
        let months = [(month, current)] + available.compactMap { previous in
            store.calculator.summary(store.ledger, month: previous, today: EasternTime.today).map { (previous, $0) }
        }
        return Section("Month comparison") {
            ForEach(rows, id: \.self) { row in
                VStack(alignment: .leading, spacing: 6) {
                    FinanceCategoryLabel(row, title: row == "overall" ? "Overall spending" : nil, palette: store.calculator.chartColors).font(.lifeLabel)
                    ForEach(months, id: \.0) { date, summary in
                        let (spent, limit) = summary.comparison(for: row)
                        LabeledContent(FinanceDates.label(date)) {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(FinanceMoney.label(spent)).monospacedDigit()
                                if let limit {
                                    Text("of \(FinanceMoney.label(limit.cents))\(limit.recurring ? " recurring" : "")")
                                        .font(.lifeCaption).foregroundStyle(LifeTheme.muted)
                                }
                            }
                        }
                        .font(.subheadline)
                    }
                }.padding(.vertical, 3)
            }
            if available.isEmpty {
                Text("No prior month yet.").foregroundStyle(.secondary)
            }
        }
    }

    private func goals(_ summary: FinanceSummary) -> some View {
        Section("Annual goals · \(String(month.prefix(4)))") {
            ForEach(["savings", "investing"], id: \.self) { key in
                if let goal = summary.goal[key] {
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent(key == "savings" ? "Cash savings" : "Personal investing",
                                       value: FinanceMoney.label(goal.contributed))
                        if let target = goal.target, target > 0 {
                            ProgressView(value: min(1, Double(goal.contributed) / Double(target)))
                                .accessibilityLabel("Annual goal progress")
                            Text("Target \(FinanceMoney.label(target))").font(.lifeCaption).foregroundStyle(LifeTheme.muted)
                        } else {
                            Text("No annual target set").font(.lifeCaption).foregroundStyle(LifeTheme.muted)
                        }
                    }
                }
            }
        }
    }
}

struct FinanceMonthPicker: View {
    @Binding var month: String

    var body: some View {
        HStack {
            Button { month = FinanceDates.offset(month, by: -1) } label: {
                Image(systemName: "chevron.left").padding(5)
            }
            .accessibilityLabel("Previous month")
            Spacer()
            Text(FinanceDates.label(month)).font(.lifeLabel)
            Spacer()
            Button { month = FinanceDates.offset(month, by: 1) } label: {
                Image(systemName: "chevron.right").padding(5)
            }
            .accessibilityLabel("Next month")
        }
        .buttonStyle(.borderless)
    }
}

struct FinanceScopePicker: View {
    let title: String
    let scopes: [String]
    @Binding var selection: String
    var palette: [String: String] = [:]

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(scopes, id: \.self) { scope in
                FinanceCategoryLabel(scope, title: scope == "overall" ? "Overall" : nil, palette: palette).tag(scope)
            }
        }
    }
}

private struct FinanceCoverageEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: FinanceStore
    @State private var day = Date()

    var body: some View {
        Form {
            Section {
                DatePicker("Expenses entered through", selection: $day, in: ...Date.now, displayedComponents: .date)
                    .environment(\.timeZone, EasternTime.zone)
                Button("Use today") { day = Date() }
            } footer: {
                Text("Mark the last date you’ve finished entering expenses. Saving another expense doesn’t move this date.")
            }
            Section {
                FinanceSubmit(title: "Save date", disabled: EasternTime.key(day) == store.enteredThrough) {
                    try await store.saveEnteredThrough(EasternTime.key(day))
                    dismiss()
                }
                if !store.enteredThrough.isEmpty {
                    FinanceSubmit(title: "Clear date", destructive: true) {
                        try await store.saveEnteredThrough("")
                        dismiss()
                    }
                }
            }
        }
        .lifeListBackground()
        .navigationTitle("Entered through")
        .onAppear { day = EasternTime.date(store.enteredThrough) ?? .now }
    }
}

private struct FinanceWallEditor: View {
    @ObservedObject var store: FinanceStore
    @State private var settings = FinanceWallSettings()

    var body: some View {
        Form {
            Section {
                Toggle("Show Money on Pi", isOn: $settings.enabled)
                if settings.enabled {
                    Picker("Finance view", selection: $settings.view) {
                        Text("Money overview").tag("overview")
                        Text("Charts & insights").tag("charts")
                    }
                    FinanceMonthPicker(month: $settings.month)
                    if settings.view == "charts" {
                        Picker("Budget and breakdown period", selection: $settings.period) {
                            Text("First half of month").tag("H1")
                            Text("Second half of month").tag("H2")
                            Text("Whole month").tag("month")
                            Text("Year").tag("year")
                        }
                        Picker("Spending breakdown by", selection: $settings.grouping) {
                            Text("Categories").tag("category")
                            Text("Groups").tag("group")
                        }
                    } else {
                        FinanceScopePicker(title: "Compare", scopes: store.calculator.scopes, selection: $settings.filter, palette: store.calculator.chartColors)
                    }
                }
            } footer: {
                Text(settings.view == "charts" && settings.enabled
                     ? "The board shows the monthly trend, breakdown, budget bars, period summary, and annual wealth. Longer lists rotate automatically."
                     : "Changes the physical wall after you apply. Your private review is independent of the wall.")
            }
            FinanceSubmit(title: "Apply to wall", disabled: settings == store.wall, success: "Wall settings saved.") {
                try await store.saveWall(settings)
            }
        }
        .lifeListBackground()
        .navigationTitle("Pi controls")
        .onAppear { settings = store.wall }
    }
}

struct FinanceSubmit: View {
    let title: String
    var disabled = false
    var success: String? = nil
    var destructive = false
    let action: @MainActor () async throws -> Void
    @State private var saving = false
    @State private var confirming = false
    @State private var failure: String?
    @State private var done = false

    var body: some View {
        Button(title, role: destructive ? .destructive : nil) {
            if destructive { confirming = true } else { perform() }
        }
        .disabled(disabled || saving)
        .confirmationDialog(title + "?", isPresented: $confirming, titleVisibility: .visible) {
            Button(title, role: .destructive) { perform() }
        }
        if saving { ProgressView("Saving…") }
        if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
        if done, let success { Text(success).font(.footnote).foregroundStyle(.secondary) }
    }

    private func perform() {
        failure = nil
        done = false
        saving = true
        Task {
            defer { saving = false }
            do { try await action(); done = true }
            catch { failure = error.localizedDescription }
        }
    }
}
