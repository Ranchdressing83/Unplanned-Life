import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if store.signedIn {
            TabView {
                HabitsView()
                    .tabItem { Label("Home", image: "house") }
                NavigationStack {
                    HabitOverview(showsHeader: true)
                        .toolbar(.hidden, for: .navigationBar)
                }
                .tabItem { Label("Wall", image: "calendar") }
                StatsView()
                    .tabItem { Label("Stats", image: "chart-no-axes-column") }
                FinanceView()
                    .tabItem { Label("Finance", image: "wallet") }
                SettingsView()
                    .tabItem { Label("Settings", image: "settings") }
            }
            .task {
                await store.refresh()
                await store.reportPhoneTheme(isDark: colorScheme == .dark)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    if !Task.isCancelled {
                        store.updateDate()
                        await store.refreshDisplaySettings()
                        await store.syncPhoneTheme()
                    }
                }
            }
            .onChange(of: colorScheme) { scheme in
                Task { await store.reportPhoneTheme(isDark: scheme == .dark) }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    Task {
                        await store.refresh()
                        await store.reportPhoneTheme(isDark: colorScheme == .dark)
                    }
                }
            }
            .alert("Unplanned Life", isPresented: Binding(
                get: { !store.status.isEmpty },
                set: { if !$0 { store.status = "" } }
            )) {
                Button("OK", role: .cancel) { store.status = "" }
            } message: {
                Text(store.status)
            }
        } else {
            SignInView()
        }
    }
}

struct SignInView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            Form {
                Section("Firebase") {
                    TextField("Email", text: $store.email)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                    SecureField("Password", text: $store.password)
                    Button("Sign in") {
                        Task { await store.signInFirebase() }
                    }
                    .disabled(!store.config.firebaseReady)
                    if !store.config.firebaseReady {
                        Text("Add FirebaseConfig.plist from the example file. Do not commit it.")
                            .font(.footnote)
                    }
                }
                Section("Home Wi-Fi Pi") {
                    Text("Host \(store.config.piHost)")
                    SecureField("Dashboard password", text: $store.piPassword)
                    Button("Connect on home Wi-Fi") {
                        Task { await store.connectPi() }
                    }
                }
                if !store.status.isEmpty {
                    Text(store.status).foregroundStyle(.red)
                }
            }
            .lifeListBackground()
            .navigationTitle("Unplanned Life")
        }
    }
}

struct CalendarEventsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        List {
            if store.events.isEmpty {
                Text("No calendar events").font(.lifeBody).foregroundStyle(LifeTheme.muted)
            }
            ForEach(store.events) { event in
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.title).font(.lifeLabel)
                    Text(event.all_day ? "\(event.start_date) all day" : "\(event.start_date) \(event.start)")
                        .font(.lifeCaption)
                        .foregroundStyle(LifeTheme.muted)
                    if !event.location.isEmpty { Text(event.location).font(.lifeBody) }
                    if !event.description.isEmpty { Text(event.description).font(.lifeCaption) }
                }
                .listRowBackground(LifeTheme.panel)
            }
        }
        .scrollContentBackground(.hidden)
        .background(LifeTheme.calendarBackground)
        .navigationTitle("Calendar Events")
        .toolbar(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackground(LifeTheme.calendarBackground, for: .navigationBar)
        .environment(\.colorScheme, .dark)
        .tint(LifeTheme.calendarToday)
        .refreshable { await store.refresh() }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var mode = "default"
    @State private var todayWindows: [DisplayWindow] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LifeHeader(title: "Settings")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section("Habits") {
                    Toggle("Hide Smoke", isOn: Binding(
                        get: { store.settings.hideSmoke == true },
                        set: { value in Task { await store.setHideSmoke(value) } }
                    ))
                    NavigationLink {
                        HabitAppearanceView(appearance: store.habitAppearance)
                    } label: {
                        Label("Names, colors, and order", systemImage: "slider.horizontal.3")
                    }
                    .frame(minHeight: 48)
                }
                Section {
                    Text(powerStatus)
                        .foregroundStyle(.secondary)
                    Button("Turn Off") { Task { await store.setPower(.off) } }
                    Button("Turn On for One Hour") { Task { await store.setPower(.on) } }
                    Button("Follow Schedule") { Task { await store.setPower(.schedule) } }
                    if !store.powerMessage.isEmpty {
                        Text(store.powerMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Display Power")
                } footer: {
                    Text("Follow Schedule restores Eastern display hours. The wall stays off during an off window, including 10:00 AM–6:00 PM unless today’s hours say otherwise.")
                }
                Section {
                    Toggle("Match iPhone appearance", isOn: Binding(
                        get: { store.settings.matchesPhoneTheme },
                        set: { store.updateWallAppearance(followPhoneTheme: $0) }
                    ))
                    if !store.settings.matchesPhoneTheme {
                        Toggle("Dark mode", isOn: Binding(
                            get: { store.settings.darkMode },
                            set: { store.updateWallAppearance(darkMode: $0) }
                        ))
                    }
                    Toggle("Show tasks on wall", isOn: Binding(
                        get: { store.settings.showWallTasks != false },
                        set: { store.updateWallAppearance(showTasks: $0) }
                    ))
                    Picker("Look", selection: Binding(
                        get: { store.settings.look },
                        set: { store.updateWallAppearance(look: $0) }
                    )) {
                        Text("Month calendar").tag("month")
                        Text("Year calendar").tag("year")
                        Text("Habit board").tag("habits")
                        Text("Clock, weather, and transit").tag("clock")
                    }
                } header: {
                    Text("Wall Appearance")
                } footer: {
                    if !store.wallAppearanceMessage.isEmpty {
                        Text(store.wallAppearanceMessage)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                Section("Today's hours") {
                    Picker("Hours", selection: $mode) {
                        Text("Use weekly schedule").tag("default")
                        Text("Keep on (work from home)").tag("keep_on")
                        Text("Custom off windows").tag("custom")
                    }
                    if mode == "custom" {
                        DisplayWindowEditor(windows: $todayWindows)
                    }
                    Button("Save today's hours") {
                        Task {
                            await store.setTodayMode(mode, windows: mode == "custom" ? todayWindows : nil)
                        }
                    }
                    .disabled(mode == "custom" && todayWindows.isEmpty)
                }
                Section {
                    ForEach(DisplayWeekday.allCases) { weekday in
                        NavigationLink {
                            WeeklyHoursEditor(weekday: weekday, settings: store.settings)
                        } label: {
                            LabeledContent(weekday.label, value: scheduleText(weekday))
                        }
                    }
                } header: {
                    Text("Weekly display hours")
                } footer: {
                    Text("Times are Eastern. Today's hours can override the weekly schedule.")
                }
            }
            .font(.lifeBody)
            .lifeListBackground()
            .disabled(store.busy)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear(perform: loadSettings)
            .onChange(of: store.settings.dayOverrides) { _ in loadSettings() }
            .onChange(of: store.settings.weeklyWindows) { _ in
                if mode != "custom" { loadSettings() }
            }
            .onChange(of: store.today) { _ in loadSettings() }
            .refreshable { await store.refresh() }
        }
    }

    private var powerStatus: String {
        if !store.settings.displayOn { return "Manual off" }
        if let until = store.settings.displayOnUntil,
           let end = ISO8601DateFormatter().date(from: until), end > Date() {
            return "On until \(end.formatted(date: .omitted, time: .shortened))"
        }
        return "Following the display schedule. Off hours can keep the wall blank."
    }

    private func loadSettings() {
        let override = store.settings.dayOverrides[store.today]
        mode = override?.mode ?? "default"
        let weekday = DisplayWeekday(date: EasternTime.date(store.today) ?? Date())
        todayWindows = override?.windows ?? store.settings.windows(for: weekday)
    }

    private func scheduleText(_ weekday: DisplayWeekday) -> String {
        guard let windows = store.settings.weeklyWindows?[weekday.rawValue] else { return "Default hours" }
        if windows.isEmpty { return "No off windows" }
        return windows.map { "\($0.start)–\($0.end)" }.joined(separator: ", ")
    }
}

private struct WeeklyHoursEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let weekday: DisplayWeekday
    @State private var mode: String
    @State private var windows: [DisplayWindow]

    init(weekday: DisplayWeekday, settings: DisplaySettings) {
        self.weekday = weekday
        let custom = settings.weeklyWindows?[weekday.rawValue]
        _mode = State(initialValue: custom.map { $0.isEmpty ? "keep_on" : "custom" } ?? "default")
        _windows = State(initialValue: custom?.isEmpty == false ? settings.windows(for: weekday) : settings.defaultWindows)
    }

    var body: some View {
        Form {
            Section {
                Picker("Hours", selection: $mode) {
                    Text("Use default hours").tag("default")
                    Text("No off windows").tag("keep_on")
                    Text("Custom off windows").tag("custom")
                }
                if mode == "custom" {
                    DisplayWindowEditor(windows: $windows)
                }
            } footer: {
                Text("Times are Eastern. If the end is earlier than the start, the window ends the next day.")
            }
        }
        .lifeListBackground()
        .navigationTitle(weekday.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        let schedule = mode == "default" ? nil : (mode == "keep_on" ? [] : windows)
                        if await store.saveWeeklyHours(weekday, windows: schedule) { dismiss() }
                    }
                }
                .disabled(store.busy || (mode == "custom" && windows.isEmpty))
            }
        }
        .disabled(store.busy)
    }
}

private struct DisplayWindowEditor: View {
    @Binding var windows: [DisplayWindow]

    var body: some View {
        Group {
            ForEach(windows.indices, id: \.self) { index in
                VStack(alignment: .leading) {
                    DatePicker("Off from", selection: time($windows[index].start), displayedComponents: .hourAndMinute)
                    DatePicker("Off until", selection: time($windows[index].end), displayedComponents: .hourAndMinute)
                    Button("Remove window", role: .destructive) { windows.remove(at: index) }
                }
            }
            Button("Add off window") {
                windows.append(DisplayWindow(start: "10:00", end: "18:00", action: "off"))
            }
            .disabled(windows.count >= 8)
        }
        .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
    }

    // A fixed UTC reference date keeps these wall-clock times independent of daylight saving.
    private func time(_ value: Binding<String>) -> Binding<Date> {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "HH:mm"
        return Binding(
            get: { formatter.date(from: value.wrappedValue) ?? Date(timeIntervalSince1970: 0) },
            set: { value.wrappedValue = formatter.string(from: $0) }
        )
    }
}
