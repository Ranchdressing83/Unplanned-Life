import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if store.signedIn {
            TabView {
                HabitsView()
                    .tabItem { Label("Habits", systemImage: "checkmark.square") }
                TasksView()
                    .tabItem { Label("Tasks", systemImage: "list.bullet") }
                SleepView()
                    .tabItem { Label("Sleep", systemImage: "bed.double") }
                CalendarView()
                    .tabItem { Label("Calendar", systemImage: "calendar") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gear") }
            }
            .task {
                await store.refresh()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    if !Task.isCancelled { store.updateDate() }
                }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active { Task { await store.refresh() } }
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
            .navigationTitle("Habits")
        }
    }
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
    @State private var look = "month"
    @State private var darkMode = true
    @State private var firstStart = "00:00"
    @State private var firstEnd = "07:00"
    @State private var secondStart = "10:00"
    @State private var secondEnd = "18:00"

    var body: some View {
        NavigationStack {
            Form {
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
                Section("Appearance") {
                    Toggle("Dark mode", isOn: $darkMode)
                    Picker("Look", selection: $look) {
                        Text("Month calendar").tag("month")
                        Text("Habit board").tag("habits")
                    }
                    Button("Save Appearance") {
                        Task { await store.saveAppearance(look: look, darkMode: darkMode) }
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
            .disabled(store.busy)
            .navigationTitle("Settings")
            .onAppear(perform: loadSettings)
            .onChange(of: store.settings.dayOverrides) { _ in loadSettings() }
            .onChange(of: store.settings.look) { look = $0 }
            .onChange(of: store.settings.darkMode) { darkMode = $0 }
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
        look = store.settings.look
        darkMode = store.settings.darkMode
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
