import Foundation
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published var email = UserDefaults.standard.string(forKey: "email") ?? ""
    @Published var password = ""
    @Published var signedIn = false
    @Published var usingPi = false
    @Published var status = ""
    @Published var busy = false {
        didSet {
            if !busy { saveNextCalendarDayEdit() }
        }
    }
    @Published var days: [String: HabitMarks] = [:]
    @Published var tasks: [TodoItem] = []
    @Published var settings = DisplaySettings() {
        didSet { settingsRevision += 1 }
    }
    @Published var events: [CalendarEvent] = []
    @Published var yearEventDates: Set<String> = []
    @Published var awayDays: [String: AwayDay] = [:]
    @Published var starredDays: [String: StarredDay] = [:]
    @Published var today = EasternTime.today
    @Published var powerMessage = ""
    @Published private(set) var wallAppearanceMessage = ""

    let config = AppConfig.load()
    private lazy var firebase = FirebaseClient(config: config)
    private(set) lazy var finance = FinanceStore(client: firebase)
    private lazy var pi = PiClient(config: config)
    private var phoneUsesDarkMode: Bool?
    private var settingsRevision = 0
    private var pendingHabitDays: Set<String> = []
    private var habitWriteGeneration: [String: Int] = [:]
    private var pendingCalendarDayEdits: [CalendarDayKey: CalendarDayEdit] = [:]
    private var calendarDayDebounce: [CalendarDayKey: Task<Void, Never>] = [:]
    private var savingCalendarDayEdit: (key: CalendarDayKey, edit: CalendarDayEdit)?

    private struct CalendarDayKey: Hashable {
        enum Kind: Hashable { case travel, star }
        let day: String
        let kind: Kind
    }

    private struct CalendarDayEdit {
        // nil removes the marker. An empty string saves the marker without a note.
        let text: String?
    }

    var summaries: [Habit: HabitSummary] {
        HabitMath.summarize(days: days, today: today)
    }

    var habitAppearance: HabitAppearance {
        settings.habitAppearance ?? HabitAppearance()
    }

    var visibleHabits: [Habit] {
        habitAppearance.habits.filter { $0 != .smoke || settings.hideSmoke != true }
    }

    var sleepHistory: [(day: String, minutes: Int)] {
        days.compactMap { day, marks in
            guard day <= today, let minutes = marks.sleepMinutes else { return nil }
            return (day, minutes)
        }.sorted { $0.day > $1.day }
    }

    var weeklySleep: (average: Int, nights: Int)? {
        guard let date = EasternTime.date(today),
              let first = EasternTime.calendar.date(byAdding: .day, value: -6, to: date) else { return nil }
        let start = EasternTime.key(first)
        let entries = sleepHistory.filter { $0.day >= start }
        guard !entries.isEmpty else { return nil }
        let total = entries.reduce(0) { $0 + $1.minutes }
        return (Int((Double(total) / Double(entries.count)).rounded()), entries.count)
    }

    func signInFirebase() async {
        do {
            try await firebase.signIn(email: email, password: password)
            settings = try await firebase.loadSettings()
            UserDefaults.standard.set(email, forKey: "email")
            usingPi = false
            status = ""
            signedIn = true
        } catch {
            status = error.localizedDescription
        }
    }

    func returnToSignIn() {
        firebase.signOut()
        signedIn = false
        usingPi = false
        status = ""
    }

    func updateDate() {
        today = EasternTime.today
    }

    func refresh() async {
        // Refresh must not flip `busy`. Habit toggles and other controls stay
        // tappable while the first load or a foreground reload is in flight.
        updateDate()
        do {
            if usingPi {
                let payload = try await pi.dashboard()
                today = payload["today"] as? String ?? today
                let rawDays = payload["days"] as? [String: [String: Any]] ?? [:]
                days = mergingPendingMarks(rawDays.mapValues(HabitMarks.init(fields:)))
                settings = try Self.decode(DisplaySettings.self, payload["settings"] ?? [:])
                events = try Self.decode([CalendarEvent].self, payload["events"] ?? [])
                yearEventDates = Set(payload["yearEventDates"] as? [String] ?? [])
                awayDays = try Self.decode([String: AwayDay].self, payload["awayDays"] ?? [:])
                tasks = try await pi.loadTasks()
                starredDays = try Self.decode([String: StarredDay].self, payload["starredDays"] ?? [:])
            } else {
                days = mergingPendingMarks(try await firebase.loadHabits())
                settings = try await firebase.loadSettings()
                let calendar = try await firebase.loadCalendar()
                events = calendar.events
                yearEventDates = calendar.yearEventDates
                tasks = try await firebase.loadTasks()
                awayDays = try await firebase.loadAwayDays()
                starredDays = try await firebase.loadStarredDays()
            }
        } catch {
            status = error.localizedDescription
        }
    }

    func marks(on day: String) -> HabitMarks {
        days[day] ?? HabitMarks()
    }

    func refreshDisplaySettings() async {
        guard !busy else { return }
        let revision = settingsRevision
        do {
            let latest: DisplaySettings
            if usingPi {
                let payload = try await pi.loadSettings()
                latest = try Self.decode(DisplaySettings.self, payload["settings"] ?? [:])
            } else {
                latest = try await firebase.loadSettings()
            }
            if !busy, revision == settingsRevision, settings != latest {
                settings = latest
            }
        } catch {
            // Foreground refresh reports connection failures through the normal alert.
        }
    }

    @discardableResult
    func setHabit(_ habit: Habit, done: Bool, day: String, type: WorkoutType? = nil, other: String = "") async -> Bool {
        guard canEdit(day) else { return false }
        let previous = marks(on: day)
        var optimistic = previous
        optimistic.set(habit, done)
        let trimmed = String(other.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        if habit == .workout && done {
            optimistic.workoutType = type
            optimistic.workoutOther = type == .other ? trimmed : ""
        }
        days[day] = optimistic
        pendingHabitDays.insert(day)
        let generation = (habitWriteGeneration[day] ?? 0) + 1
        habitWriteGeneration[day] = generation
        let saved = await perform {
            var changes: [String: Any] = [habit.rawValue: done]
            if habit == .workout {
                changes["workoutType"] = type?.rawValue as Any? ?? NSNull()
                changes["workoutOther"] = type == .other ? trimmed as Any : NSNull()
            }
            if self.usingPi {
                changes["habit"] = habit.rawValue
                changes["done"] = done
                let marks = try await self.pi.setHabit(day: day, changes: changes)
                if self.habitWriteGeneration[day] == generation {
                    self.days[day] = marks
                }
            } else {
                try await self.firebase.saveDay(day, changes: changes)
                if self.habitWriteGeneration[day] == generation {
                    self.days[day] = optimistic
                }
            }
        }
        if habitWriteGeneration[day] == generation {
            pendingHabitDays.remove(day)
            if !saved { days[day] = previous }
        }
        return saved
    }

    @discardableResult
    func saveSleep(day: String, minutes: Int?) async -> Bool {
        guard canEdit(day), minutes == nil || (1...1440).contains(minutes ?? 0) else { return false }
        return await perform {
            if self.usingPi {
                self.days[day] = try await self.pi.saveSleep(day: day, minutes: minutes)
            } else {
                try await self.firebase.saveDay(day, changes: ["sleepMinutes": minutes as Any? ?? NSNull()])
                var marks = self.marks(on: day)
                marks.sleepMinutes = minutes
                self.days[day] = marks
            }
        }
    }

    @discardableResult
    func saveTask(id: String, title: String, dueDate: String?, creating: Bool) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...160).contains(title.count) else { return false }
        return await perform {
            var changes: [String: Any] = ["title": title, "dueDate": dueDate as Any? ?? NSNull()]
            if creating { changes["completed"] = false }
            try await self.writeTask(id, changes: changes)
            if let index = self.tasks.firstIndex(where: { $0.id == id }) {
                self.tasks[index].title = title
                self.tasks[index].dueDate = dueDate
            } else {
                self.tasks.append(TodoItem(id: id, title: title, dueDate: dueDate, completed: false))
            }
        }
    }

    func toggleTask(_ task: TodoItem) async {
        await perform {
            let completed = !task.completed
            try await self.writeTask(task.id, changes: ["completed": completed])
            if let index = self.tasks.firstIndex(where: { $0.id == task.id }) {
                self.tasks[index].completed = completed
            }
        }
    }

    func deleteTask(_ task: TodoItem) async {
        await perform {
            if self.usingPi {
                try await self.pi.deleteTask(task.id)
            } else {
                try await self.firebase.deleteTask(task.id)
            }
            self.tasks.removeAll { $0.id == task.id }
        }
    }

    func updateWallAppearance(
        look: String? = nil, showTasks: Bool? = nil, darkMode: Bool? = nil, followPhoneTheme: Bool? = nil
    ) {
        guard !busy else { return }
        var changes: [String: Any] = [:]
        if let look { changes["look"] = look }
        if let showTasks { changes["showWallTasks"] = showTasks }
        if let darkMode { changes["darkMode"] = darkMode }
        if let followPhoneTheme {
            changes["followPhoneTheme"] = followPhoneTheme
            if followPhoneTheme, let phoneUsesDarkMode { changes["phoneDarkMode"] = phoneUsesDarkMode }
        }

        busy = true
        wallAppearanceMessage = "Saving wall settings…"
        Task {
            defer { busy = false }
            do {
                let saved: DisplaySettings
                if usingPi {
                    let response = try await pi.saveSettings(changes)
                    saved = try Self.decode(DisplaySettings.self, response["settings"] ?? [:])
                } else {
                    try await firebase.saveDisplayPreferences(changes)
                    saved = try await firebase.loadSettings()
                }
                settings = saved
                guard (look == nil || saved.look == look),
                      (showTasks == nil || saved.showWallTasks == showTasks),
                      (darkMode == nil || saved.darkMode == darkMode),
                      (followPhoneTheme == nil || saved.followPhoneTheme == followPhoneTheme) else {
                    wallAppearanceMessage = usingPi
                        ? "The Pi did not apply that setting. Update the Pi software and reload the wall."
                        : "Firebase did not confirm that wall setting. Try again."
                    return
                }
                wallAppearanceMessage = "Saved. The wall refreshes automatically."
            } catch {
                wallAppearanceMessage = "Couldn’t save the wall settings. \(error.localizedDescription)"
            }
        }
    }

    func setHideSmoke(_ hideSmoke: Bool) async {
        await perform {
            if self.usingPi {
                _ = try await self.pi.saveSettings(["hideSmoke": hideSmoke])
            } else {
                try await self.firebase.saveDisplayPreferences(["hideSmoke": hideSmoke])
            }
            self.settings.hideSmoke = hideSmoke
        }
    }

    func reportPhoneTheme(isDark: Bool) async {
        phoneUsesDarkMode = isDark
        await syncPhoneTheme()
    }

    func syncPhoneTheme() async {
        guard settings.matchesPhoneTheme, let dark = phoneUsesDarkMode, settings.phoneDarkMode != dark else {
            return
        }
        await perform {
            if self.usingPi {
                _ = try await self.pi.saveSettings(["phoneDarkMode": dark])
            } else {
                try await self.firebase.saveDisplayPreferences(["phoneDarkMode": dark])
            }
            self.settings.phoneDarkMode = dark
        }
    }

    func saveAwayDay(_ day: String, away: Bool, city: String) async -> Bool {
        let city = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard EasternTime.date(day) != nil, city.unicodeScalars.count <= 80 else { return false }
        return await saveCalendarDayText(away ? city : nil, for: CalendarDayKey(day: day, kind: .travel))
    }

    private func saveCalendarDayText(_ text: String?, for key: CalendarDayKey) async -> Bool {
        return await perform {
            switch key.kind {
            case .travel:
                let entry = text.map(AwayDay.init(city:))
                if self.usingPi {
                    try await self.pi.saveAwayDay(key.day, entry: entry)
                } else {
                    try await self.firebase.saveAwayDay(key.day, entry: entry)
                }
                self.awayDays[key.day] = entry
            case .star:
                let entry = text.map(StarredDay.init(reason:))
                if self.usingPi {
                    try await self.pi.saveStarredDay(key.day, entry: entry)
                } else {
                    try await self.firebase.saveStarredDay(key.day, entry: entry)
                }
                self.starredDays[key.day] = entry
            }
        }
    }

    func travelStatus(on day: String) -> AwayDay? {
        calendarDayText(for: CalendarDayKey(day: day, kind: .travel)).map(AwayDay.init(city:))
    }

    func starredStatus(on day: String) -> StarredDay? {
        calendarDayText(for: CalendarDayKey(day: day, kind: .star)).map(StarredDay.init(reason:))
    }

    func updateTravelStatus(_ day: String, away: Bool, city: String, debounced: Bool = false) {
        let city = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !away || city.unicodeScalars.count <= 80 else { return }
        updateCalendarDayText(away ? city : nil, for: CalendarDayKey(day: day, kind: .travel), debounced: debounced)
    }

    func updateStarredStatus(_ day: String, starred: Bool, reason: String, debounced: Bool = false) {
        let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !starred || reason.unicodeScalars.count <= StarredDay.reasonLimit else { return }
        updateCalendarDayText(starred ? reason : nil, for: CalendarDayKey(day: day, kind: .star), debounced: debounced)
    }

    private func calendarDayText(for key: CalendarDayKey) -> String? {
        if let pending = pendingCalendarDayEdits[key] { return pending.text }
        if let savingCalendarDayEdit, savingCalendarDayEdit.key == key { return savingCalendarDayEdit.edit.text }
        return savedCalendarDayText(for: key)
    }

    private func savedCalendarDayText(for key: CalendarDayKey) -> String? {
        switch key.kind {
        case .travel: return awayDays[key.day]?.city
        case .star: return starredDays[key.day]?.reason
        }
    }

    private func updateCalendarDayText(_ text: String?, for key: CalendarDayKey, debounced: Bool) {
        guard EasternTime.date(key.day) != nil, text != calendarDayText(for: key) else { return }
        calendarDayDebounce.removeValue(forKey: key)?.cancel()
        pendingCalendarDayEdits[key] = CalendarDayEdit(text: text)
        if debounced {
            calendarDayDebounce[key] = Task {
                do { try await Task.sleep(for: .milliseconds(400)) }
                catch { return }
                guard !Task.isCancelled else { return }
                calendarDayDebounce.removeValue(forKey: key)
                saveNextCalendarDayEdit()
            }
        } else {
            saveNextCalendarDayEdit()
        }
    }

    private func saveNextCalendarDayEdit() {
        guard !busy, savingCalendarDayEdit == nil,
              pendingCalendarDayEdits.keys.contains(where: { calendarDayDebounce[$0] == nil }) else { return }
        Task {
            guard !busy, savingCalendarDayEdit == nil,
                  let key = pendingCalendarDayEdits.keys.first(where: { calendarDayDebounce[$0] == nil }),
                  let edit = pendingCalendarDayEdits.removeValue(forKey: key) else { return }
            if edit.text != savedCalendarDayText(for: key) {
                savingCalendarDayEdit = (key, edit)
                _ = await saveCalendarDayText(edit.text, for: key)
                savingCalendarDayEdit = nil
            }
            saveNextCalendarDayEdit()
        }
    }

    func saveHabitAppearance(_ appearance: HabitAppearance) async -> Bool {
        await perform {
            if self.usingPi {
                let data = try JSONEncoder().encode(appearance)
                let value = try JSONSerialization.jsonObject(with: data)
                let result = try await self.pi.saveSettings(["habitAppearance": value])
                self.settings = try Self.decode(DisplaySettings.self, result["settings"] ?? [:])
            } else {
                try await self.firebase.saveHabitAppearance(appearance)
                self.settings.habitAppearance = appearance
            }
        }
    }

    func setPower(_ power: DisplayPower) async {
        await perform {
            if self.usingPi {
                let result = try await self.pi.saveSettings(["power": power.rawValue])
                self.settings = try Self.decode(DisplaySettings.self, result["settings"] ?? [:])
                let control = result["displayPower"] as? [String: Any]
                switch control?["status"] as? String {
                case "accepted":
                    self.powerMessage = "Pi requested display \(result["screen"] as? String ?? "power")."
                case "disabled":
                    self.powerMessage = "Hardware power control is disabled on the Pi."
                default:
                    self.powerMessage = "The Pi could not control the monitor."
                }
            } else {
                let on = power != .off
                let until = power == .on ? ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600)) : ""
                try await self.firebase.saveDisplayPower(on: on, until: until)
                self.settings.displayOn = on
                self.settings.displayOnUntil = until
                self.powerMessage = "Display request sent to the Pi."
            }
        }
    }

    func setTodayMode(_ mode: String, windows: [DisplayWindow]? = nil) async {
        updateDate()
        let day = today
        if mode == "custom", let windows, windows.contains(where: { !Self.validTime($0.start) || !Self.validTime($0.end) }) {
            status = "Enter off hours in HH:mm format."
            return
        }
        let override = mode == "default" ? nil : DayOverride(mode: mode, windows: windows)
        await perform {
            if self.usingPi {
                var value: [String: Any] = ["date": day, "mode": mode]
                if let windows {
                    value["windows"] = windows.map { ["start": $0.start, "end": $0.end, "action": $0.action] }
                }
                _ = try await self.pi.saveSettings(["dayOverride": value])
            } else {
                try await self.firebase.saveHours(day: day, override: override)
            }
            self.settings.dayOverrides[day] = override
        }
    }

    func saveWeeklyHours(_ weekday: DisplayWeekday, windows: [DisplayWindow]?) async -> Bool {
        await perform {
            if self.usingPi {
                let value: [String: Any] = [
                    "weekday": weekday.rawValue,
                    "windows": windows?.map(\.fields) as Any? ?? NSNull(),
                ]
                let result = try await self.pi.saveSettings(["weeklyHours": value])
                self.settings = try Self.decode(DisplaySettings.self, result["settings"] ?? [:])
                guard self.settings.weeklyWindows != nil else {
                    throw NSError(domain: "Pi", code: 0, userInfo: [
                        NSLocalizedDescriptionKey: "Update the wall server to save weekly display hours.",
                    ])
                }
            } else {
                try await self.firebase.saveWeeklyHours(weekday, windows: windows)
                var weekly = self.settings.weeklyWindows ?? [:]
                weekly[weekday.rawValue] = windows
                self.settings.weeklyWindows = weekly
            }
        }
    }

    private func canEdit(_ day: String) -> Bool {
        updateDate()
        guard EasternTime.date(day) != nil, day <= today else {
            status = "Future days cannot be edited."
            return false
        }
        return true
    }

    private func writeTask(_ id: String, changes: [String: Any]) async throws {
        if usingPi {
            try await pi.saveTask(id, changes: changes)
        } else {
            try await firebase.saveTask(id, changes: changes)
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ value: Any) throws -> T {
        let data = try JSONSerialization.data(withJSONObject: value)
        return try JSONDecoder().decode(type, from: data)
    }

    private static func validTime(_ time: String) -> Bool {
        time.range(of: "^(?:[01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil
    }

    private func mergingPendingMarks(_ loaded: [String: HabitMarks]) -> [String: HabitMarks] {
        var merged = loaded
        for day in pendingHabitDays {
            if let marks = days[day] { merged[day] = marks }
        }
        return merged
    }

    @discardableResult
    private func perform(_ action: () async throws -> Void) async -> Bool {
        while busy {
            try? await Task.sleep(for: .milliseconds(15))
        }
        busy = true
        defer { busy = false }
        do {
            try await action()
            return true
        } catch {
            status = error.localizedDescription
            return false
        }
    }
}
