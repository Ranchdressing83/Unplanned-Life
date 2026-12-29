import SwiftUI

struct HabitsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editingWorkout = false

    var body: some View {
        NavigationStack {
            List {
                Section(EasternTime.dayLabel(store.today)) {
                    HabitControls(day: store.today, showsSummary: true, editingWorkout: $editingWorkout)
                }
                Section {
                    NavigationLink("Monthly Habit Overview") { HabitOverview() }
                }
                Text("Check Smoke if you smoked that day. Use your own definition of a No Spend Day.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("Habits")
            .refreshable { await store.refresh() }
            .sheet(isPresented: $editingWorkout) { WorkoutEditor(day: store.today) }
        }
    }
}

private struct HabitControls: View {
    @EnvironmentObject private var store: AppStore
    let day: String
    var showsSummary = false
    @Binding var editingWorkout: Bool

    var body: some View {
        ForEach(Habit.allCases) { habit in
            Toggle(isOn: Binding(
                get: { store.marks(on: day).value(for: habit) },
                set: { done in Task { await store.setHabit(habit, done: done, day: day) } }
            )) {
                VStack(alignment: .leading) {
                    Text(habit.label)
                    if showsSummary, let summary = store.summaries[habit] {
                        Text("Streak \(summary.streak) · Month \(summary.month) · Year \(summary.year)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(store.busy)
            if habit == .workout && store.marks(on: day).value(for: .workout) {
                Button {
                    editingWorkout = true
                } label: {
                    LabeledContent("Workout Type", value: store.marks(on: day).workoutLabel)
                }
            }
        }
    }
}

private struct HabitOverview: View {
    @EnvironmentObject private var store: AppStore
    @State private var month = EasternTime.calendar.dateInterval(of: .month, for: Date())!.start
    @State private var selectedDay: SelectedDay?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
    private let colors: [Color] = [.orange, .blue, .cyan, .purple, .green]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left").padding(8) }
                        .accessibilityLabel("Previous month")
                    Spacer()
                    Text(EasternTime.monthLabel(month)).font(.headline)
                    Spacer()
                    Button { shiftMonth(1) } label: { Image(systemName: "chevron.right").padding(8) }
                        .accessibilityLabel("Next month")
                        .disabled(EasternTime.calendar.isDate(month, equalTo: Date(), toGranularity: .month))
                }
                LazyVGrid(columns: columns, spacing: 5) {
                    ForEach(Array(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].enumerated()), id: \.offset) { _, label in
                        Text(label).font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    ForEach(0..<leadingDays, id: \.self) { _ in Color.clear.frame(height: 1) }
                    ForEach(dates, id: \.self, content: dayCell)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), alignment: .leading)], spacing: 10) {
                    ForEach(Array(Habit.allCases.enumerated()), id: \.element.id) { index, habit in
                        Label {
                            Text(habit.label)
                        } icon: {
                            Circle().fill(colors[index]).frame(width: 7, height: 7)
                        }
                        .font(.caption)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Habit Overview")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
        .sheet(item: $selectedDay) { HabitDayEditor(day: $0.id) }
    }

    private var leadingDays: Int {
        EasternTime.calendar.component(.weekday, from: month) - 1
    }

    private var dates: [Date] {
        let calendar = EasternTime.calendar
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month) }
    }

    private func shiftMonth(_ step: Int) {
        if let date = EasternTime.calendar.date(byAdding: .month, value: step, to: month) {
            month = date
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let key = EasternTime.key(date)
        let marks = store.marks(on: key)
        let future = key > store.today
        let checked = Habit.allCases.filter { marks.value(for: $0) }.map(\.label)
        return Button {
            selectedDay = SelectedDay(id: key)
        } label: {
            VStack(spacing: 5) {
                Text(EasternTime.calendar.component(.day, from: date).formatted())
                    .font(.subheadline.monospacedDigit())
                    .fontWeight(key == store.today ? .bold : .regular)
                HStack(spacing: 2) {
                    ForEach(Array(Habit.allCases.enumerated()), id: \.element.id) { index, habit in
                        Circle()
                            .fill(!future && marks.value(for: habit) ? colors[index] : Color.secondary.opacity(0.24))
                            .frame(width: 4.5, height: 4.5)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(key == store.today ? Color.accentColor.opacity(0.17) : Color.secondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .opacity(future ? 0.4 : 1)
        .disabled(future)
        .accessibilityLabel(EasternTime.dayLabel(key))
        .accessibilityValue(future ? "Future date" : checked.isEmpty ? "No habits checked" : checked.joined(separator: ", "))
    }
}

struct SelectedDay: Identifiable {
    let id: String
}

private struct HabitDayEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var editingWorkout = false
    let day: String

    var body: some View {
        NavigationStack {
            Form {
                HabitControls(day: day, editingWorkout: $editingWorkout)
                if !store.status.isEmpty { Text(store.status).foregroundStyle(.red) }
            }
            .navigationTitle(EasternTime.dayLabel(day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $editingWorkout) { WorkoutEditor(day: day) }
        }
    }
}

private struct WorkoutEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var type: WorkoutType?
    @State private var other = ""
    let day: String

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $type) {
                    Text("None").tag(WorkoutType?.none)
                    ForEach(WorkoutType.allCases) { type in
                        Text(type.label).tag(Optional(type))
                    }
                }
                if type == .other {
                    TextField("Workout details", text: $other)
                }
                if !store.status.isEmpty { Text(store.status).foregroundStyle(.red) }
            }
            .navigationTitle("Workout Details")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                type = store.marks(on: day).workoutType
                other = store.marks(on: day).workoutOther
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            if await store.setHabit(.workout, done: true, day: day, type: type, other: other) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(store.busy || (type == .other && other.count > 120))
                }
            }
        }
    }
}
