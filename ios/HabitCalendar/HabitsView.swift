import SwiftUI

struct HabitsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editingWorkout = false
    @State private var addingTravel = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    dailyProgress
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Habits").font(.lifeHeading).accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            HabitControls(day: store.today, cardRows: true, editingWorkout: $editingWorkout)
                        }
                        .lifeCard()
                        Text("Use your own definition of a no-spend day.")
                            .font(.lifeCaption)
                            .foregroundStyle(LifeTheme.muted)
                    }
                    travelShortcut
                    VStack(spacing: 1) {
                        shortcut("Log expense", icon: "wallet.pass") { FinanceView(quickEntry: true) }
                        shortcut("Monthly Habit Overview", icon: "calendar") { HabitOverview() }
                        shortcut("Tasks", icon: "checklist") { TasksView() }
                        shortcut("Sleep", icon: "bed.double") { SleepView() }
                    }
                    .lifeCard()
                }
                .padding(20)
            }
            .background(LifeTheme.background)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await store.refresh() }
            .sheet(isPresented: $editingWorkout) { WorkoutEditor(day: store.today) }
            .sheet(isPresented: $addingTravel) {
                TravelDayEditor(date: EasternTime.date(store.today) ?? .now)
            }
        }
    }

    private var travelShortcut: some View {
        Button {
            addingTravel = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "airplane")
                    .foregroundStyle(LifeTheme.awayInk)
                    .frame(width: 37, height: 37)
                    .background(LifeTheme.awayBackground, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Add travel day").font(.lifeLabel)
                    if let trip = store.awayDays[store.today] {
                        Text("Today · \(trip.label)")
                            .font(.lifeCaption)
                            .foregroundStyle(LifeTheme.awayInk)
                    }
                }
                Spacer()
                Image(systemName: "plus")
                    .foregroundStyle(LifeTheme.awayInk)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .contentShape(Rectangle())
            .lifeCard(radius: 22)
        }
        .buttonStyle(.plain)
    }

    private var dailyProgress: some View {
        let habits = store.visibleHabits.filter { !$0.isNegative }
        let marks = store.marks(on: store.today)
        let checked = habits.filter { marks.value(for: $0) }.count
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Today").font(.lifeTitle).accessibilityAddTraits(.isHeader)
                Text(EasternTime.dayLabel(store.today)).font(.lifeBody)
                    .foregroundStyle(LifeTheme.forestDetail)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Habits completed").font(.lifeLabel)
                Spacer()
                Text("\(checked) / \(habits.count)").font(.lifeNumber(22))
            }
            HStack(spacing: 5) {
                ForEach(habits) { habit in
                    Capsule()
                        .fill(marks.value(for: habit) ? store.habitAppearance.swatch(for: habit).fill : LifeTheme.forestTrack)
                        .frame(height: 7)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(20)
        .foregroundStyle(LifeTheme.onForest)
        .background(LifeTheme.forest, in: RoundedRectangle(cornerRadius: 22))
    }

    private func shortcut<Destination: View>(
        _ title: String, icon: String, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
                .toolbar(.visible, for: .navigationBar)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(LifeTheme.purple)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(title).font(.lifeLabel)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(LifeTheme.muted)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 49)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct HabitControls: View {
    @EnvironmentObject private var store: AppStore
    let day: String
    var cardRows = false
    @Binding var editingWorkout: Bool

    var body: some View {
        ForEach(store.visibleHabits) { habit in
            Toggle(isOn: Binding(
                get: { store.marks(on: day).value(for: habit) },
                set: { done in Task { await store.setHabit(habit, done: done, day: day) } }
            )) {
                HStack(spacing: 12) {
                    HabitIcon(habit: habit, swatch: store.habitAppearance.swatch(for: habit))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.habitAppearance.name(for: habit)).font(.lifeLabel)
                        if habit.isNegative {
                            Text(habit == .drink ? "Log if you drank alcohol" : "Log if you smoked")
                                .font(.lifeCaption)
                                .foregroundStyle(LifeTheme.negative)
                        }
                    }
                }
            }
            .tint(habit.isNegative ? LifeTheme.negative : store.habitAppearance.swatch(for: habit).fill)
            .disabled(store.busy)
            .padding(.vertical, cardRows ? 8 : 0)
            .padding(.horizontal, cardRows ? 12 : 0)
            if habit == .workout && store.marks(on: day).value(for: .workout) {
                Button {
                    editingWorkout = true
                } label: {
                    LabeledContent("Workout Type", value: store.marks(on: day).workoutLabel)
                        .font(.lifeCaption)
                        .frame(minHeight: 48)
                }
                .padding(.horizontal, cardRows ? 12 : 0)
            }
            if cardRows && habit != store.visibleHabits.last {
                Divider().padding(.horizontal, 12)
            }
        }
    }
}

struct HabitOverview: View {
    private enum Period: String, CaseIterable, Identifiable {
        case month = "Month", year = "Year"
        var id: Self { self }
    }

    @EnvironmentObject private var store: AppStore
    @State private var month = EasternTime.calendar.dateInterval(of: .month, for: Date())!.start
    @State private var selectedDay: SelectedDay?
    @State private var period = Period.month
    var showsHeader = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
    private let miniColumns = Array(repeating: GridItem(.flexible(), spacing: 1), count: 7)

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if showsHeader { LifeHeader(title: "Calendar") }
                Picker("Calendar view", selection: $period) {
                    ForEach(Period.allCases) { period in
                        Text(period.rawValue).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                pager
                if period == .month {
                    monthGrid
                } else {
                    yearGrid
                }
                legend
                NavigationLink {
                    CalendarEventsView()
                } label: {
                    HStack {
                        Label("Calendar events", systemImage: "calendar")
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote)
                    }
                    .font(.lifeLabel)
                    .padding(16)
                    .foregroundStyle(LifeTheme.calendarToday)
                    .lifeCard(fill: LifeTheme.calendarPanel, border: LifeTheme.calendarLine)
                }
            }
            .padding(20)
        }
        .background(LifeTheme.calendarBackground.ignoresSafeArea(edges: .bottom))
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackground(LifeTheme.calendarBackground, for: .navigationBar)
        .refreshable { await store.refresh() }
        .sheet(item: $selectedDay) { HabitDayEditor(day: $0.id).preferredColorScheme(.dark) }
        .environment(\.colorScheme, .dark)
        .tint(LifeTheme.calendarToday)
    }

    private var pager: some View {
        HStack {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 48, height: 48)
            }
            .accessibilityLabel("Previous \(period.rawValue.lowercased())")
            Spacer()
            Text(period == .month ? EasternTime.monthLabel(month) : EasternTime.yearLabel(month))
                .font(.lifeHeading)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").frame(width: 48, height: 48)
            }
            .accessibilityLabel("Next \(period.rawValue.lowercased())")
        }
        .foregroundStyle(LifeTheme.calendarToday)
        .lifeCard(radius: 12, fill: LifeTheme.calendarPanel, border: LifeTheme.calendarLine)
    }

    private var monthGrid: some View {
        LazyVGrid(columns: columns, spacing: 5) {
            ForEach(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], id: \.self) { label in
                Text(label).font(.lifeCaption).foregroundStyle(LifeTheme.muted).accessibilityHidden(true)
            }
            ForEach(0..<leadingDays(in: month), id: \.self) { _ in Color.clear.frame(height: 1) }
            ForEach(dates(in: month), id: \.self, content: dayCell)
        }
    }

    private var yearGrid: some View {
        let calendar = EasternTime.calendar
        let start = calendar.dateInterval(of: .year, for: month)?.start ?? month
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 10)], spacing: 10) {
            ForEach(0..<12) { offset in
                if let date = calendar.date(byAdding: .month, value: offset, to: start) {
                    yearMonth(date)
                }
            }
        }
    }

    private func yearMonth(_ start: Date) -> some View {
        let leading = leadingDays(in: start)
        let days = dates(in: start)
        let awayCount = days.filter { store.awayDays[EasternTime.key($0)] != nil }.count
        let starCount = days.filter { store.starredDays[EasternTime.key($0)] != nil }.count
        let eventCount = days.filter { store.yearEventDates.contains(EasternTime.key($0)) }.count
        return Button {
            month = start
            period = .month
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(EasternTime.monthName(start)).font(.lifeLabel)
                LazyVGrid(columns: miniColumns, spacing: 1) {
                    ForEach(0..<42) { index in
                        if days.indices.contains(index - leading) {
                            miniDay(days[index - leading])
                        } else {
                            Color.clear.frame(height: 17)
                        }
                    }
                }
            }
            .padding(8)
            .lifeCard(radius: 12, fill: LifeTheme.calendarPanel, border: LifeTheme.calendarLine)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(EasternTime.monthLabel(start))
        .accessibilityValue("\(awayCount) days out of town, \(starCount) starred days, \(eventCount) days with calendar events")
        .accessibilityHint("Open month")
    }

    private func miniDay(_ date: Date) -> some View {
        let key = EasternTime.key(date)
        let away = store.awayDays[key] != nil
        let marks = store.marks(on: key)
        let checked = store.visibleHabits.filter { marks.value(for: $0) }
        let hasEvent = store.yearEventDates.contains(key)
        return Text(EasternTime.calendar.component(.day, from: date).formatted())
            .font(.lifeNumber(8, relativeTo: .caption2))
            .foregroundStyle(away ? LifeTheme.awayInk : .primary)
            .frame(maxWidth: .infinity, minHeight: 17)
            .background(dayFill(key, away: away), in: RoundedRectangle(cornerRadius: 3))
            .overlay {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(key == store.today ? LifeTheme.calendarToday : .clear, lineWidth: 1)
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 1) {
                    if hasEvent { Circle().fill(LifeTheme.muted).frame(width: 2.5, height: 2.5) }
                    if checked.contains(where: { !$0.isNegative }) {
                        Circle().fill(HabitColor.teal.fill).frame(width: 2.5, height: 2.5)
                    }
                    if checked.contains(where: \.isNegative) {
                        Rectangle().fill(LifeTheme.negative).frame(width: 2.5, height: 2.5)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if store.starredDays[key] != nil {
                    Image(systemName: "star.fill")
                        .font(.system(size: 5))
                        .foregroundStyle(LifeTheme.starInk)
                }
            }
            .accessibilityHidden(true)
    }

    private var legend: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), alignment: .leading)], spacing: 10) {
            if period == .month {
                ForEach(store.visibleHabits) { habit in
                    Label {
                        Text(store.habitAppearance.name(for: habit))
                    } icon: {
                        habitMark(habit, checked: true, size: 8)
                    }
                }
            }
            Label("Out of town", systemImage: "airplane")
                .foregroundStyle(LifeTheme.awayInk)
            Label {
                Text("Starred day")
            } icon: {
                Image(systemName: "star.fill").foregroundStyle(LifeTheme.starInk)
            }
            if period == .year {
                Label("Events", systemImage: "circle.fill").foregroundStyle(LifeTheme.muted)
                Label("Completed", systemImage: "circle.fill").foregroundStyle(LifeTheme.tint)
                Label("Logged", systemImage: "square.fill").foregroundStyle(LifeTheme.negative)
            }
        }
        .font(.lifeCaption)
        .padding(12)
        .lifeCard(fill: LifeTheme.calendarPanel, border: LifeTheme.calendarLine)
    }

    private func leadingDays(in month: Date) -> Int {
        EasternTime.calendar.component(.weekday, from: month) - 1
    }

    private func dates(in month: Date) -> [Date] {
        let calendar = EasternTime.calendar
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month) }
    }

    private func shift(_ step: Int) {
        if let date = EasternTime.calendar.date(byAdding: period == .month ? .month : .year, value: step, to: month) {
            month = date
        }
    }

    private func dayFill(_ day: String, away: Bool) -> Color {
        if away { return LifeTheme.awayBackground }
        return day == store.today ? LifeTheme.calendarTodayFill : LifeTheme.calendarPanel
    }

    private func habitMark(_ habit: Habit, checked: Bool, size: CGFloat) -> some View {
        let fill = habit.isNegative ? LifeTheme.negative : store.habitAppearance.swatch(for: habit).fill
        return RoundedRectangle(cornerRadius: habit.isNegative && checked ? 1 : size / 2)
            .fill(checked ? fill : LifeTheme.calendarLine)
            .frame(width: size, height: size)
    }

    private func dayCell(_ date: Date) -> some View {
        let key = EasternTime.key(date)
        let marks = store.marks(on: key)
        let future = key > store.today
        let habits = store.visibleHabits
        let away = store.awayDays[key]
        let starred = store.starredDays[key]
        let checked = habits.filter { marks.value(for: $0) }.map { habit in
            let name = store.habitAppearance.name(for: habit)
            return habit.isNegative ? "\(name) logged" : name
        }
        let accessibility = [
            away?.label,
            starred?.label,
            future ? "Future date" : checked.joined(separator: ", "),
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return Button {
            selectedDay = SelectedDay(id: key)
        } label: {
            VStack(spacing: 5) {
                HStack(spacing: 2) {
                    Text(EasternTime.calendar.component(.day, from: date).formatted())
                        .font(.lifeNumber(12))
                    if away != nil {
                        Image(systemName: "airplane")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    if starred != nil {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(LifeTheme.starInk)
                    }
                }
                HStack(spacing: 2) {
                    if future {
                        Spacer().frame(height: 4.5)
                    } else {
                        ForEach(habits) { habit in
                            habitMark(habit, checked: marks.value(for: habit), size: 4.5)
                        }
                    }
                }
            }
            .foregroundStyle(away != nil ? LifeTheme.awayInk : future ? LifeTheme.muted : .primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(dayFill(key, away: away != nil), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(key == store.today ? LifeTheme.calendarToday : away != nil ? LifeTheme.awayBorder : LifeTheme.calendarLine,
                                  lineWidth: key == store.today ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(EasternTime.dayLabel(key) + (key == store.today ? ", today" : ""))
        .accessibilityValue(accessibility)
        .accessibilityHint("Open day")
    }
}

struct SelectedDay: Identifiable {
    let id: String
}

private struct HabitDayEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var editingWorkout = false
    @State private var showStarSection = false
    let day: String

    var body: some View {
        NavigationStack {
            Form {
                let star = store.starredStatus(on: day)
                if day > store.today || star != nil || showStarSection {
                    CalendarDayMarkerControls(day: day, marker: .star, text: star?.reason)
                }
                CalendarDayMarkerControls(day: day, marker: .travel, text: store.travelStatus(on: day)?.city)
                if day <= store.today {
                    Section("Habits") {
                        HabitControls(day: day, editingWorkout: $editingWorkout)
                    }
                }
                if !store.status.isEmpty { Text(store.status).foregroundStyle(.red) }
            }
            .lifeListBackground()
            .navigationTitle(EasternTime.dayLabel(day))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { showStarSection = day > store.today || store.starredStatus(on: day) != nil }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $editingWorkout) { WorkoutEditor(day: day) }
        }
    }
}

private struct CalendarDayMarkerControls: View {
    enum Marker {
        case travel, star

        var title: String { self == .travel ? "Travel" : "Look forward to" }
        var icon: String { self == .travel ? "airplane" : "star" }
        var toggleLabel: String { self == .travel ? "Out of town" : "Star this day" }
        var fieldLabel: String { self == .travel ? "City (optional)" : "Reason (optional)" }
        var limit: Int { self == .travel ? 80 : StarredDay.reasonLimit }
    }

    @EnvironmentObject private var store: AppStore
    @State private var enabled: Bool
    @State private var text: String
    let day: String
    let marker: Marker

    init(day: String, marker: Marker, text: String?) {
        self.day = day
        self.marker = marker
        _enabled = State(initialValue: text != nil)
        _text = State(initialValue: text ?? "")
    }

    var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let tooLong = trimmed.unicodeScalars.count > marker.limit
        Section {
            Toggle(marker.toggleLabel, isOn: $enabled)
                .onChange(of: enabled) { value in
                    save(enabled: value, text: tooLong ? "" : trimmed, debounced: false)
                }
            if enabled {
                TextField(marker.fieldLabel, text: $text)
                    .textInputAutocapitalization(marker == .travel ? .words : .sentences)
                    .onChange(of: trimmed) { value in
                        save(enabled: true, text: value, debounced: true)
                    }
            }
        } header: {
            Label(marker.title, systemImage: marker.icon)
        } footer: {
            if enabled && tooLong {
                Text("Use \(marker.limit) characters or fewer.")
            }
        }
    }

    private func save(enabled: Bool, text: String, debounced: Bool) {
        switch marker {
        case .travel: store.updateTravelStatus(day, away: enabled, city: text, debounced: debounced)
        case .star: store.updateStarredStatus(day, starred: enabled, reason: text, debounced: debounced)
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
            .lifeListBackground()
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
