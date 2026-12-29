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
        .lifeListBackground()
        .navigationTitle("Calendar Events")
        .toolbar(.visible, for: .navigationBar)
        .refreshable { await store.refresh() }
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
                Section("Display Power") {
                    Text(powerStatus)
                        .foregroundStyle(.secondary)
                    Button("Turn Off") { Task { await store.setPower(.off) } }
                    Button("Turn On for One Hour") { Task { await store.setPower(.on) } }
                    Button("Follow Schedule") { Task { await store.setPower(.schedule) } }
                    if !store.powerMessage.isEmpty {
                        Text(store.powerMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Toggle("Match iPhone appearance", isOn: Binding(
                        get: { store.settings.followPhoneTheme != false },
                        set: { store.updateWallAppearance(followPhoneTheme: $0) }
                    ))
                    if store.settings.followPhoneTheme == false {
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
            }
            .font(.lifeBody)
            .lifeListBackground()
            .disabled(store.busy)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear(perform: loadSettings)
            .onChange(of: store.settings.dayOverrides) { _ in loadSettings() }
            .refreshable { await store.refresh() }
        }
    }

    private var powerStatus: String {
        if !store.settings.displayOn { return "Manual off" }
        if let until = store.settings.displayOnUntil,
           let end = ISO8601DateFormatter().date(from: until), end > Date() {
            return "On until \(end.formatted(date: .omitted, time: .shortened))"
        }
        return "Following the display schedule"
    }

    private func loadSettings() {
        let override = store.settings.dayOverrides[store.today]
        mode = override?.mode ?? "default"
        let windows = override?.windows ?? store.settings.defaultWindows
        if let first = windows.first {
            firstStart = first.start
            firstEnd = first.end
        }
        if windows.count > 1 {
            secondStart = windows[1].start
            secondEnd = windows[1].end
        }
    }

}
