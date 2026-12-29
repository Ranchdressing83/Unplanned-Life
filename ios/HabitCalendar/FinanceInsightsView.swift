import Charts
import SwiftUI

struct FinanceCategoryLabel: View {
    let key: String
    var title: String? = nil
    let palette: [String: String]

    init(_ key: String, title: String? = nil, palette: [String: String]) {
        self.key = key
        self.title = title
        self.palette = palette
    }

    var body: some View {
        HStack(spacing: 7) {
            if let hex = palette[key] {
                Circle()
                    .fill(financeChartColor(hex))
                    .frame(width: 9, height: 9)
                    .accessibilityHidden(true)
            }
            Text(title ?? key)
        }
    }
}

private func financeChartColor(_ hex: String) -> Color {
    guard let rgb = UInt32(hex.dropFirst(), radix: 16) else { return .secondary }
    return Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
                 green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
}

struct FinanceInsightsView: View {
    @ObservedObject var store: FinanceStore
    @State var month: String
    @State private var period = "month"
    @State private var half = "H1"
    @State private var grouping = "category"
    @State private var selected: String?
    private let groupNames = ["Lifestyle", "Essentials", "Wealth", "Other"]
    private let wealthCategories = ["Savings", "Investments - Brokerage", "Investments - Company Stock"]

    var body: some View {
        List {
            Section {
                Picker("Period", selection: $period) {
                    Text("Half month").tag("half")
                    Text("Month").tag("month")
                    Text("Year").tag("year")
                }.pickerStyle(.segmented)
                if period == "year" { yearPicker } else { FinanceMonthPicker(month: $month) }
                if period == "half" {
                    Picker("Half of month", selection: $half) {
                        Text("1st–15th").tag("H1")
                        Text("16th–end").tag("H2")
                    }.pickerStyle(.segmented)
                }
            }
            if let charts = store.calculator.charts(store.ledger, month: month, period: period == "half" ? half : period,
                                                   grouping: grouping, today: EasternTime.today) {
                if period == "month" { trend(charts) }
                distribution(charts)
                budgets(charts)
                rollup(charts)
                if period == "year" { wealth(charts) }
            } else {
                Text("Finance charts are unavailable.")
            }
        }
        .lifeListBackground()
        .navigationTitle("Charts & insights")
        .refreshable { await store.refresh() }
        .onChange(of: month) { _ in selected = nil }
        .onChange(of: period) { _ in selected = nil }
        .onChange(of: half) { _ in selected = nil }
        .onChange(of: grouping) { _ in selected = nil }
    }

    private var palette: [String: String] { store.calculator.chartColors }

    private var yearPicker: some View {
        HStack {
            Button { month = FinanceDates.offset(month, by: -12) } label: { Image(systemName: "chevron.left").padding(5) }
                .accessibilityLabel("Previous year")
            Spacer()
            Text(month.prefix(4)).font(.lifeLabel)
            Spacer()
            Button { month = FinanceDates.offset(month, by: 12) } label: { Image(systemName: "chevron.right").padding(5) }
                .accessibilityLabel("Next year")
        }.buttonStyle(.borderless)
    }

    private func trend(_ charts: FinanceCharts) -> some View {
        Section("Spending over the month") {
            if let last = charts.trend.last, last.cents > 0 {
                Text(FinanceMoney.label(last.cents)).font(.lifeHeading).monospacedDigit()
                Chart(charts.trend, id: \.day) { point in
                    AreaMark(x: .value("Day", point.day), y: .value("Spending", Double(point.cents) / 100))
                        .foregroundStyle(financeChartColor("#DCEEE2").opacity(0.65))
                    LineMark(x: .value("Day", point.day), y: .value("Spending", Double(point.cents) / 100))
                        .foregroundStyle(financeChartColor("#245D45"))
                    if point.day == last.day {
                        PointMark(x: .value("Day", point.day), y: .value("Spending", Double(point.cents) / 100))
                            .foregroundStyle(financeChartColor("#7C5BA8"))
                    }
                }
                .chartXScale(domain: 1...charts.dayCount)
                .chartXAxis {
                    AxisMarks(values: [1, 8, 15, 22, charts.dayCount]) {
                        AxisGridLine()
                        AxisValueLabel()
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) {
                        AxisGridLine()
                        AxisValueLabel(format: .currency(code: "USD").precision(.fractionLength(0)))
                    }
                }
                .frame(height: 155)
                .accessibilityLabel("Cumulative spending, \(FinanceMoney.label(last.cents))")
            } else {
                Text("No spending recorded this month.").foregroundStyle(.secondary)
            }
        }
    }

    private func distribution(_ charts: FinanceCharts) -> some View {
        let total = charts.slices.reduce(0) { $0 + $1.cents }
        return Section("Spending breakdown") {
            Picker("Group by", selection: $grouping) {
                Text("Categories").tag("category")
                Text("Groups").tag("group")
            }.pickerStyle(.segmented)
            if total == 0 {
                Text("No expenses in this period.").foregroundStyle(.secondary)
            } else {
                donut(charts.slices, total: total)
                ForEach(charts.slices) { item in
                    Button {
                        selected = selected == item.label ? nil : item.label
                    } label: {
                        LabeledContent {
                            Text(FinanceMoney.label(item.cents)).monospacedDigit()
                        } label: {
                            FinanceCategoryLabel(item.label, palette: palette)
                        }
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == item.label ? .isSelected : [])
                }
            }
        }
    }

    private func donut(_ slices: [FinanceCharts.Slice], total: Int) -> some View {
        let focus = slices.first { $0.label == selected }
        return ZStack {
            ForEach(slices.indices, id: \.self) { index in
                let slice = slices[index]
                let preceding = slices.prefix(index).reduce(0) { $0 + $1.cents }
                Circle()
                    .trim(from: Double(preceding) / Double(total), to: Double(preceding + slice.cents) / Double(total))
                    .stroke(financeChartColor(palette[slice.label] ?? "#66736B"), lineWidth: 23)
                    .rotationEffect(.degrees(-90))
                    .opacity(focus == nil || focus?.label == slice.label ? 1 : 0.26)
            }
            VStack(spacing: 3) {
                Text(FinanceMoney.label(focus?.cents ?? total)).font(.lifeLabel).monospacedDigit()
                Text(focus?.label ?? "Total").font(.lifeCaption).foregroundStyle(LifeTheme.muted)
                    .multilineTextAlignment(.center).lineLimit(2)
            }
            .padding(25)
        }
        .frame(width: 166, height: 166)
        .padding(13)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func budgets(_ charts: FinanceCharts) -> some View {
        Section("Spending vs Budget") {
            if charts.budgetRows.isEmpty {
                Text("No budgets set for this period.").foregroundStyle(.secondary)
            } else {
                ForEach(charts.budgetRows) { budget in
                    let status = budget.portion >= 1 ? "#B5403A" : budget.portion >= 0.9 ? "#E08A3C" :
                        budget.portion >= 0.75 ? "#D6B64A" : "#245D45"
                    VStack(alignment: .leading, spacing: 6) {
                        FinanceCategoryLabel(budget.scope, title: budget.title, palette: palette).font(.lifeLabel)
                        HStack {
                            Text("\(FinanceMoney.label(budget.spent)) of \(FinanceMoney.label(budget.limit))")
                            Spacer()
                            Text(budget.portion.formatted(.percent.precision(.fractionLength(0))))
                                .fontWeight(.semibold)
                                .foregroundStyle(budget.portion >= 1 ? financeChartColor(status) : .primary)
                        }.font(.subheadline).monospacedDigit()
                        ProgressView(value: min(1, budget.portion))
                            .tint(financeChartColor(palette[budget.scope] ?? status))
                            .accessibilityLabel("Share of budget spent")
                        if period == "year" && budget.coveredMonths < 12 {
                            Text("\(budget.coveredMonths) of 12 months budgeted")
                                .font(.lifeCaption).foregroundStyle(LifeTheme.muted)
                        }
                    }.padding(.vertical, 3)
                }
            }
        }
    }

    private func rollup(_ charts: FinanceCharts) -> some View {
        Section("Period summary") {
            LabeledContent("Income", value: FinanceMoney.label(charts.income))
            ForEach(groupNames, id: \.self) { group in
                coloredAmount(group, cents: charts.groupTotals[group] ?? 0)
            }
            coloredAmount("Recurring bills", cents: charts.recurring)
            LabeledContent("Remaining cash", value: FinanceMoney.label(charts.cash))
        }
    }

    private func wealth(_ charts: FinanceCharts) -> some View {
        Section("Wealth building") {
            ForEach(wealthCategories, id: \.self) { category in
                coloredAmount(category, cents: charts.wealth[category] ?? 0)
            }
            LabeledContent("Total contributions", value: FinanceMoney.label(charts.wealth.values.reduce(0, +)))
        }
    }

    private func coloredAmount(_ key: String, cents: Int) -> some View {
        LabeledContent {
            Text(FinanceMoney.label(cents)).monospacedDigit()
        } label: {
            FinanceCategoryLabel(key, palette: palette)
        }
    }
}
