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
    @Published var days: [String: HabitMarks] = [:]
    @Published var settings = DisplaySettings()
    @Published var events: [CalendarEvent] = []
    @Published var today = EasternTime.today

    let config = AppConfig.load()
    private lazy var firebase = FirebaseClient(config: config)
    private lazy var pi = PiClient(config: config)

    var summaries: [Habit: HabitSummary] {
        HabitMath.summarize(days: days, today: today)
    }

    var todayMarks: HabitMarks {
        days[today] ?? HabitMarks()
    }

    func signInFirebase() async {
        do {
            try await firebase.signIn(email: email, password: password)
            signedIn = true
            usingPi = false
            status = ""
            await refresh()
        } catch {
            status = error.localizedDescription
        }
    }

    func connectPi() async {
        pi.password = piPassword
        do {
            try await pi.login()
            signedIn = true
            usingPi = true
            status = ""
            await refresh()
        } catch {
            status = error.localizedDescription
        }
    }

    func refresh() async {
        today = EasternTime.today
        do {
            if usingPi {
                try await refreshFromPi()
            } else {
                days = try await firebase.loadHabits()
                settings = try await firebase.loadSettings()
                events = try await firebase.loadCalendar()
            }
        } catch {
            status = error.localizedDescription
        }
    }

    func setHabit(_ habit: Habit, done: Bool) async {
        var marks = todayMarks
        marks.set(habit, done)
        days[today] = marks
        do {
            if usingPi {
                try await pi.setHabit(day: today, habit: habit, done: done)
            } else {
                try await firebase.saveHabitDay(today, marks: marks)
            }
            await refresh()
        } catch {
            status = error.localizedDescription
        }
    }

    func saveSettings() async {
        do {
            if usingPi {
                try await pi.saveSettings([
                    "look": settings.look,
                    "darkMode": settings.darkMode,
                    "displayOn": settings.displayOn,
                ])
            } else {
                try await firebase.saveSettings(settings)
            }
        } catch {
            status = error.localizedDescription
        }
    }

    func setTodayMode(_ mode: String, windows: [DisplayWindow]? = nil) async {
        if mode == "default" {
            settings.dayOverrides.removeValue(forKey: today)
        } else {
            settings.dayOverrides[today] = DayOverride(mode: mode, windows: windows)
        }
        do {
            if usingPi {
                var payload: [String: Any] = ["dayOverride": ["date": today, "mode": mode]]
                if mode == "custom", let windows {
                    payload["dayOverride"] = [
                        "date": today,
                        "mode": mode,
                        "windows": windows.map { ["start": $0.start, "end": $0.end, "action": $0.action] },
                    ]
                }
                try await pi.saveSettings(payload)
            } else {
                try await firebase.saveSettings(settings)
            }
            await refresh()
        } catch {
            status = error.localizedDescription
        }
    }

    private func refreshFromPi() async throws {
        let payload = try await pi.dashboard()
        today = payload["today"] as? String ?? EasternTime.today
        if let rawDays = payload["days"] as? [String: [String: Bool]] {
            var parsed: [String: HabitMarks] = [:]
            for (day, marks) in rawDays {
                var item = HabitMarks()
                item.workout = marks["workout"] ?? false
                item.read = marks["read"] ?? false
                item.drink = marks["drink"] ?? false
                item.smoke = marks["smoke"] ?? false
                parsed[day] = item
            }
            days = parsed
        }
        if let raw = payload["settings"] as? [String: Any] {
            settings.look = raw["look"] as? String ?? settings.look
            settings.darkMode = raw["darkMode"] as? Bool ?? true
            settings.displayOn = raw["displayOn"] as? Bool ?? true
            if let overrides = raw["dayOverrides"] as? [String: [String: Any]] {
                var parsed: [String: DayOverride] = [:]
                for (day, item) in overrides {
                    parsed[day] = DayOverride(mode: item["mode"] as? String ?? "default", windows: nil)
                }
                settings.dayOverrides = parsed
            }
        }
        if let rawEvents = payload["events"] as? [[String: Any]] {
            events = rawEvents.map {
                CalendarEvent(
                    title: $0["title"] as? String ?? "",
                    location: $0["location"] as? String ?? "",
                    description: $0["description"] as? String ?? "",
                    all_day: $0["all_day"] as? Bool ?? false,
                    start: $0["start"] as? String ?? "",
                    end: $0["end"] as? String ?? "",
                    start_date: $0["start_date"] as? String ?? ""
                )
            }
        }
    }
}
