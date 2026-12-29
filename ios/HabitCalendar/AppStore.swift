import Foundation
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    @Published var email = UserDefaults.standard.string(forKey: "email") ?? ""
    @Published var password = ""
    @Published var piPassword = ""
    @Published var signedIn = false
    @Published var usingPi = false
    @Published var status = ""
    @Published var busy = false
    @Published var days: [String: HabitMarks] = [:]
    @Published var tasks: [TodoItem] = []
    @Published var settings = DisplaySettings()
    @Published var events: [CalendarEvent] = []
    @Published var today = EasternTime.today
    @Published var powerMessage = ""

    let config = AppConfig.load()
    private lazy var firebase = FirebaseClient(config: config)
    private lazy var pi = PiClient(config: config)

    var summaries: [Habit: HabitSummary] {
        HabitMath.summarize(days: days, today: today)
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
            UserDefaults.standard.set(email, forKey: "email")
            usingPi = false
            status = ""
            signedIn = true
        } catch {
            status = error.localizedDescription
        }
    }

    func connectPi() async {
        do {
            try await pi.login(password: piPassword)
            usingPi = true
            status = ""
            signedIn = true
        } catch {
            status = error.localizedDescription
        }
    }

    func updateDate() {
        today = EasternTime.today
    }

    func refresh() async {
        await perform {
            self.updateDate()
            if self.usingPi {
                let payload = try await self.pi.dashboard()
                self.today = payload["today"] as? String ?? self.today
                let rawDays = payload["days"] as? [String: [String: Any]] ?? [:]
                self.days = rawDays.mapValues(HabitMarks.init(fields:))
                self.settings = try Self.decode(DisplaySettings.self, payload["settings"] ?? [:])
                self.events = try Self.decode([CalendarEvent].self, payload["events"] ?? [])
                self.tasks = try await self.pi.loadTasks()
            } else {
                self.days = try await self.firebase.loadHabits()
                self.settings = try await self.firebase.loadSettings()
                self.events = try await self.firebase.loadCalendar()
                self.tasks = try await self.firebase.loadTasks()
            }
        }
    }

    func marks(on day: String) -> HabitMarks {
        days[day] ?? HabitMarks()
    }

    @discardableResult
    func setHabit(_ habit: Habit, done: Bool, day: String, type: WorkoutType? = nil, other: String = "") async -> Bool {
        guard canEdit(day) else { return false }
        return await perform {
            var changes: [String: Any] = [habit.rawValue: done]
            let trimmed = String(other.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
            if habit == .workout {
                changes["workoutType"] = type?.rawValue as Any? ?? NSNull()
                changes["workoutOther"] = type == .other ? trimmed as Any : NSNull()
            }
            if self.usingPi {
                changes["habit"] = habit.rawValue
                changes["done"] = done
                self.days[day] = try await self.pi.setHabit(day: day, changes: changes)
            } else {
                try await self.firebase.saveDay(day, changes: changes)
                var marks = self.marks(on: day)
                marks.set(habit, done)
                if habit == .workout && done {
                    marks.workoutType = type
                    marks.workoutOther = type == .other ? trimmed : ""
                }
                self.days[day] = marks
            }
        }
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

    func saveAppearance(look: String, darkMode: Bool) async {
        await perform {
            if self.usingPi {
                _ = try await self.pi.saveSettings(["look": look, "darkMode": darkMode])
            } else {
                var settings = self.settings
                settings.look = look
                settings.darkMode = darkMode
                try await self.firebase.saveAppearance(settings)
            }
            self.settings.look = look
            self.settings.darkMode = darkMode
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

    @discardableResult
    private func perform(_ action: () async throws -> Void) async -> Bool {
        guard !busy else { return false }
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
