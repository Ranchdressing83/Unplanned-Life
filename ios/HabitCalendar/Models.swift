import Foundation

enum Habit: String, CaseIterable, Identifiable {
    case workout, read, drink, smoke, noSpend

    var id: String { rawValue }
    var isNegative: Bool { self == .drink || self == .smoke }

    var label: String {
        switch self {
        case .workout: return "Workout"
        case .read: return "Read"
        case .drink: return "Drink"
        case .smoke: return "Smoke"
        case .noSpend: return "No Spend Day"
        }
    }
}

enum HabitColor: String, CaseIterable, Codable, Identifiable {
    case teal, coral, orange, indigo, rose

    var id: Self { self }
}

struct HabitAppearance: Codable, Equatable {
    var names: [String: String] = [:]
    var colors: [String: HabitColor] = [:]
    var order = Habit.allCases.map(\.rawValue)

    var habits: [Habit] {
        let ordered = order.compactMap(Habit.init(rawValue:))
        return Set(ordered).count == Habit.allCases.count && ordered.count == Habit.allCases.count
            ? ordered : Habit.allCases
    }

    func name(for habit: Habit) -> String {
        names[habit.rawValue] ?? habit.label
    }

    func swatch(for habit: Habit) -> HabitColor {
        colors[habit.rawValue] ?? habit.defaultColor
    }
}

extension Habit {
    var defaultColor: HabitColor {
        switch self {
        case .workout: return .indigo
        case .read: return .orange
        case .drink: return .coral
        case .smoke: return .coral
        case .noSpend: return .rose
        }
    }
}

enum WorkoutType: String, CaseIterable, Identifiable {
    case upperPull = "upper_pull"
    case upperPush = "upper_push"
    case lower, run, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .upperPull: return "Upper (pull)"
        case .upperPush: return "Upper (push)"
        case .lower: return "Lower"
        case .run: return "Run"
        case .other: return "Other"
        }
    }
}

struct HabitMarks {
    private var marks: [Habit: Bool] = [:]
    var workoutType: WorkoutType?
    var workoutOther = ""
    var sleepMinutes: Int?

    init(fields: [String: Any] = [:]) {
        for habit in Habit.allCases {
            marks[habit] = fields[habit.rawValue] as? Bool
        }
        if value(for: .workout), let type = fields["workoutType"] as? String {
            workoutType = WorkoutType(rawValue: type)
            workoutOther = fields["workoutOther"] as? String ?? ""
        }
        sleepMinutes = fields["sleepMinutes"] as? Int
    }

    func value(for habit: Habit) -> Bool {
        marks[habit] ?? false
    }

    mutating func set(_ habit: Habit, _ done: Bool) {
        marks[habit] = done
        if habit == .workout && !done {
            workoutType = nil
            workoutOther = ""
        }
    }

    var workoutLabel: String {
        if workoutType == .other && !workoutOther.isEmpty { return workoutOther }
        return workoutType?.label ?? "No type selected"
    }
}

struct TodoItem: Identifiable, Codable {
    var id: String
    var title: String
    var dueDate: String?
    var completed: Bool
}

enum TaskGroup: String, CaseIterable, Identifiable {
    case overdue = "Overdue"
    case today = "Due Today"
    case upcoming = "Upcoming"
    case undated = "No Due Date"
    case completed = "Completed"

    var id: Self { self }

    static func group(for task: TodoItem, today: String) -> Self {
        if task.completed { return .completed }
        guard let due = task.dueDate else { return .undated }
        if due < today { return .overdue }
        if due == today { return .today }
        return .upcoming
    }
}

enum DisplayPower: String {
    case off, on, schedule
}

struct HabitSummary {
    var streak = 0
    var month = 0
    var year = 0
}

struct DisplayWindow: Codable, Equatable {
    var start: String
    var end: String
    var action: String

    var fields: [String: String] { ["start": start, "end": end, "action": action] }
}

enum DisplayWeekday: String, CaseIterable, Identifiable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    init(date: Date) {
        let day = EasternTime.calendar.component(.weekday, from: date)
        self = Self.allCases[(day + 5) % 7]
    }
}

struct DayOverride: Codable, Equatable {
    var mode: String
    var windows: [DisplayWindow]?
}

struct DisplaySettings: Codable, Equatable {
    var look: String = "month"
    var darkMode: Bool = true
    var displayOn: Bool = true
    var displayOnUntil: String?
    var defaultWindows: [DisplayWindow] = [
        DisplayWindow(start: "00:00", end: "07:00", action: "off"),
        DisplayWindow(start: "10:00", end: "18:00", action: "off"),
    ]
    var dayOverrides: [String: DayOverride] = [:]
    var weeklyWindows: [String: [DisplayWindow]]?
    var habitAppearance: HabitAppearance?
    var hideSmoke: Bool?
    var showWallTasks: Bool?
    var followPhoneTheme: Bool?
    var phoneDarkMode: Bool?

    var matchesPhoneTheme: Bool { followPhoneTheme == true }

    func windows(for weekday: DisplayWeekday) -> [DisplayWindow] {
        weeklyWindows?[weekday.rawValue] ?? defaultWindows
    }
}

struct AwayDay: Codable, Equatable {
    let city: String

    var label: String { city.isEmpty ? "Out of town" : "Out of town in \(city)" }
}

struct StarredDay: Codable, Equatable {
    static let reasonLimit = 120
    let reason: String

    var label: String { reason.isEmpty ? "Starred day" : "Starred: \(reason)" }
}

struct CalendarSnapshot {
    var events: [CalendarEvent] = []
    var yearEventDates: Set<String> = []
}

struct CalendarEvent: Identifiable, Codable {
    var id: String { "\(start_date)-\(title)-\(start)" }
    var title: String
    var location: String
    var description: String
    var all_day: Bool
    var start: String
    var end: String
    var start_date: String
}

struct AppConfig {
    var projectId: String = ""
    var apiKey: String = ""
    var piHost: String = "raspberrypi.local"
    var piPort: String = "5000"

    var firebaseReady: Bool { !projectId.isEmpty && !apiKey.isEmpty && !projectId.contains("YOUR_") && !apiKey.contains("YOUR_") }

    static func load() -> AppConfig {
        var config = AppConfig()
        guard let url = Bundle.main.url(forResource: "FirebaseConfig", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else {
            return config
        }
        config.projectId = plist["PROJECT_ID"] as? String ?? ""
        config.apiKey = plist["API_KEY"] as? String ?? ""
        config.piHost = plist["PI_HOST"] as? String ?? config.piHost
        config.piPort = plist["PI_PORT"] as? String ?? config.piPort
        return config
    }
}

enum EasternTime {
    static let zone = TimeZone(identifier: "America/New_York") ?? .current

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    static var today: String { key(Date()) }
    static var monthLabel: String { monthLabel(Date()) }

    static func key(_ date: Date) -> String {
        formatter("yyyy-MM-dd").string(from: date)
    }

    static func date(_ key: String) -> Date? {
        let formatter = formatter("yyyy-MM-dd")
        guard let date = formatter.date(from: key), formatter.string(from: date) == key else { return nil }
        return date
    }

    static func monthLabel(_ date: Date) -> String {
        formatter("MMMM yyyy").string(from: date)
    }

    static func monthName(_ date: Date) -> String {
        formatter("MMMM").string(from: date)
    }

    static func yearLabel(_ date: Date) -> String {
        formatter("yyyy").string(from: date)
    }

    static func dayLabel(_ key: String) -> String {
        date(key).map { formatter("EEE, MMM d, yyyy").string(from: $0) } ?? key
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = zone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}

enum HabitMath {
    static func summarize(days: [String: HabitMarks], today: String) -> [Habit: HabitSummary] {
        guard let todayDate = EasternTime.date(today) else { return [:] }
        let calendar = EasternTime.calendar
        let dated = days.compactMap { key, marks -> (Date, HabitMarks)? in
            guard key <= today, let date = EasternTime.date(key) else { return nil }
            return (date, marks)
        }
        return Dictionary(uniqueKeysWithValues: Habit.allCases.map { habit in
            let done = Set(dated.compactMap { date, marks in marks.value(for: habit) ? date : nil })
            return (habit, HabitSummary(
                streak: streak(done: done, today: todayDate),
                month: done.filter { calendar.isDate($0, equalTo: todayDate, toGranularity: .month) }.count,
                year: done.filter { calendar.isDate($0, equalTo: todayDate, toGranularity: .year) }.count
            ))
        })
    }

    private static func streak(done: Set<Date>, today: Date) -> Int {
        let calendar = EasternTime.calendar
        var cursor = done.contains(today) ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var count = 0
        while done.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }
}
