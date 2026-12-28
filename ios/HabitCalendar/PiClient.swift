import Foundation

final class PiClient {
    let config: AppConfig
    var password: String = ""

    init(config: AppConfig) {
        self.config = config
    }

    private var base: String {
        "http://\(config.piHost):\(config.piPort)"
    }

    func login() async throws {
        var request = URLRequest(url: URL(string: "\(base)/login")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = "password=\(password.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? password)"
        request.httpBody = body.data(using: .utf8)
        _ = try await URLSession.shared.data(for: request)
    }

    func dashboard() async throws -> [String: Any] {
        let (data, _) = try await URLSession.shared.data(from: URL(string: "\(base)/api/dashboard")!)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    func setHabit(day: String, habit: Habit, done: Bool) async throws {
        var request = URLRequest(url: URL(string: "\(base)/api/habits")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "date": day,
            "habit": habit.rawValue,
            "done": done,
        ])
        _ = try await URLSession.shared.data(for: request)
    }

    func saveSettings(_ payload: [String: Any]) async throws {
        var request = URLRequest(url: URL(string: "\(base)/api/settings")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        _ = try await URLSession.shared.data(for: request)
    }
}
