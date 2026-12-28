import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        if store.signedIn {
            TabView {
                HabitsView()
                    .tabItem { Label("Habits", systemImage: "checkmark.square") }
                CalendarView()
                    .tabItem { Label("Calendar", systemImage: "calendar") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gear") }
            }
            .task { await store.refresh() }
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
            .navigationTitle("Habits")
        }
    }
}

struct HabitsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            List {
                Text(store.today)
                ForEach(Habit.allCases) { habit in
                    let summary = store.summaries[habit] ?? HabitSummary()
                    Toggle(isOn: Binding(
                        get: { store.todayMarks.value(for: habit) },
                        set: { done in Task { await store.setHabit(habit, done: done) } }
                    )) {
                        VStack(alignment: .leading) {
                            Text(habit.label)
                            Text("streak \(summary.streak) · month \(summary.month) · year \(summary.year)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if habitNote {
                    Text("An X on Smoke means smoked that day.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Habits")
            .refreshable { await store.refresh() }
        }
    }

    private var habitNote: Bool { true }
}

struct CalendarView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            List(store.events) { event in
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.title).font(.headline)
                    Text(event.all_day ? "\(event.start_date) all day" : "\(event.start_date) \(event.start)")
                        .font(.subheadline)
                    if !event.location.isEmpty { Text(event.location) }
                    if !event.description.isEmpty { Text(event.description).font(.footnote) }
                }
            }
            .navigationTitle(EasternTime.monthLabel)
            .refreshable { await store.refresh() }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var mode = "default"
    @State private var firstStart = "00:00"
    @State private var firstEnd = "07:00"
    @State private var secondStart = "10:00"
    @State private var secondEnd = "18:00"

    var body: some View {
        NavigationStack {
            Form {
                Section("Display") {
                    Toggle("Display on", isOn: $store.settings.displayOn)
                    Toggle("Dark mode", isOn: $store.settings.darkMode)
                    Picker("Look", selection: $store.settings.look) {
                        Text("Month calendar").tag("month")
                        Text("Habit board").tag("habits")
                    }
                    Button("Save display settings") {
                        Task { await store.saveSettings() }
                    }
                }
                Section("Today's hours") {
                    Picker("Hours", selection: $mode) {
                        Text("Default 12–7am and 10am–6pm").tag("default")
                        Text("Keep on (work from home)").tag("keep_on")
                        Text("Custom off windows").tag("custom")
                    }
                    if mode == "custom" {
                        TextField("Off start", text: $firstStart)
                        TextField("Off end", text: $firstEnd)
                        TextField("Off start", text: $secondStart)
                        TextField("Off end", text: $secondEnd)
                    }
                    Button("Save today's hours") {
                        Task {
                            let windows = [
                                DisplayWindow(start: firstStart, end: firstEnd, action: "off"),
                                DisplayWindow(start: secondStart, end: secondEnd, action: "off"),
                            ]
                            await store.setTodayMode(mode, windows: mode == "custom" ? windows : nil)
                        }
                    }
                }
                if !store.status.isEmpty {
                    Text(store.status).foregroundStyle(.red)
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                mode = store.settings.dayOverrides[store.today]?.mode ?? "default"
            }
        }
    }
}
