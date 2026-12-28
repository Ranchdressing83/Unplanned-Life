import Foundation

enum Habit: String, CaseIterable, Identifiable {
    case workout, read, drink, smoke

    var id: String { rawValue }

    var label: String {
        switch self {
        case .workout: return "Workout"
        case .read: return "Read"
        case .drink: return "Drink"
        case .smoke: return "Smoke"
        }
    }
}

struct HabitMarks: Codable {
    var workout = false
    var read = false
    var drink = false
    var smoke = false

    func value(for habit: Habit) -> Bool {
        switch habit {
        case .workout: return workout
        case .read: return read
        case .drink: return drink
        case .smoke: return smoke
        }
    }

    mutating func set(_ habit: Habit, _ done: Bool) {
        switch habit {
        case .workout: workout = done
        case .read: read = done
        case .drink: drink = done
        case .smoke: smoke = done
        }
    }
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
}

struct DayOverride: Codable, Equatable {
    var mode: String
    var windows: [DisplayWindow]?
}

struct DisplaySettings: Codable {
    var look: String = "month"
    var darkMode: Bool = true
    var displayOn: Bool = true
    var defaultWindows: [DisplayWindow] = [
        DisplayWindow(start: "00:00", end: "07:00", action: "off"),
        DisplayWindow(start: "10:00", end: "18:00", action: "off"),
    ]
    var dayOverrides: [String: DayOverride] = [:]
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

    static var today: String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    static var monthLabel: String {
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: Date())
    }
}

enum HabitMath {
    static func summarize(days: [String: HabitMarks], today: String) -> [Habit: HabitSummary] {
        var result: [Habit: HabitSummary] = [:]
        let todayDate = parse(today)
        for habit in Habit.allCases {
            let done = Set(days.compactMap { key, marks in marks.value(for: habit) ? parse(key) : nil })
            result[habit] = HabitSummary(
                streak: streak(done: done, today: todayDate),
                month: done.filter { sameMonth($0, todayDate) }.count,
                year: done.filter { Calendar.current.component(.year, from: $0) == Calendar.current.component(.year, from: todayDate) }.count
            )
        }
        return result
    }

    static func streak(done: Set<Date>, today: Date) -> Int {
        var cursor = done.contains(today) ? today : Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today
        var count = 0
        while done.contains(cursor) {
            count += 1
            guard let previous = Calendar.current.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    static func parse(_ value: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = EasternTime.zone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value) ?? Date()
    }

    static func sameMonth(_ left: Date, _ right: Date) -> Bool {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.component(.year, from: left) == calendar.component(.year, from: right)
            && calendar.component(.month, from: left) == calendar.component(.month, from: right)
    }
}
