import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let summaries = store.summaries
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LifeHeader(title: "Stats", subtitle: monthLabel)
                    weeklyActivity
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Monthly activity").font(.lifeHeading).accessibilityAddTraits(.isHeader)
                        ForEach(store.visibleHabits) { habit in
                            let summary = summaries[habit] ?? HabitSummary()
                            if habit.isNegative {
                                occurrences(for: habit, summary: summary)
                            } else {
                                progress(for: habit, summary: summary)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(LifeTheme.background)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await store.refresh() }
        }
    }

    private var monthLabel: String {
        EasternTime.date(store.today).map { EasternTime.monthLabel($0) } ?? EasternTime.monthLabel
    }

    private var elapsedDays: Int {
        EasternTime.date(store.today).map { EasternTime.calendar.component(.day, from: $0) } ?? 1
    }

    private var weeklyActivity: some View {
        let calendar = EasternTime.calendar
        let today = EasternTime.date(store.today) ?? Date()
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let habits = store.visibleHabits.filter { !$0.isNegative }
        let weekday = Date.FormatStyle(timeZone: EasternTime.zone).weekday(.narrow)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Completed in the last 7 days").font(.lifeHeading).accessibilityAddTraits(.isHeader)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days, id: \.self) { date in
                    let day = EasternTime.key(date)
                    let checked = habits.filter { store.marks(on: day).value(for: $0) }.count
                    VStack(spacing: 5) {
                        Text(checked.formatted()).font(.lifeNumber(12))
                        GeometryReader { size in
                            let height = max(4, size.size.height * CGFloat(checked) / CGFloat(habits.count))
                            VStack {
                                Spacer(minLength: 0)
                                Capsule()
                                    .fill(checked == 0 ? LifeTheme.border : HabitColor.teal.fill)
                                    .frame(height: height)
                            }
                            .frame(maxWidth: .infinity)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.7), value: checked)
                        }
                        .frame(height: 60)
                        Text(date.formatted(weekday))
                            .font(.lifeCaption)
                            .foregroundStyle(LifeTheme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(EasternTime.dayLabel(day))
                    .accessibilityValue("\(checked) habits completed")
                }
            }
        }
        .padding(16)
        .lifeCard()
    }

    private func occurrences(for habit: Habit, summary: HabitSummary) -> some View {
        HStack(spacing: 12) {
            HabitIcon(habit: habit, swatch: store.habitAppearance.swatch(for: habit))
            VStack(alignment: .leading, spacing: 5) {
                Text(store.habitAppearance.name(for: habit)).font(.lifeLabel)
                Text("Days logged · Month \(summary.month) · Year \(summary.year)")
                    .font(.lifeCaption)
                    .foregroundStyle(LifeTheme.negative)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .lifeCard()
        .accessibilityElement(children: .combine)
    }

    private func progress(for habit: Habit, summary: HabitSummary) -> some View {
        let swatch = store.habitAppearance.swatch(for: habit)
        let rate = min(1.0, Double(summary.month) / Double(elapsedDays))
        return HStack(alignment: .top, spacing: 12) {
            HabitIcon(habit: habit, swatch: swatch)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.habitAppearance.name(for: habit)).font(.lifeLabel)
                    Spacer()
                    Text(rate, format: .percent.precision(.fractionLength(0))).font(.lifeNumber(14))
                }
                ProgressView(value: rate)
                    .tint(swatch.fill)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.7), value: rate)
                    .accessibilityHidden(true)
                Text("\(summary.month) of \(elapsedDays) days · Streak \(summary.streak) · Year \(summary.year)")
                    .font(.lifeCaption)
                    .foregroundStyle(LifeTheme.muted)
            }
        }
        .padding(16)
        .lifeCard()
        .accessibilityElement(children: .combine)
    }
}
