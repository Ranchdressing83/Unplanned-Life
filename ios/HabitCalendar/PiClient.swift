import Foundation

final class PiClient {
    let config: AppConfig

    init(config: AppConfig) {
        self.config = config
    }

    func login(password: String) async throws -> [String: Any] {
        var url = URLComponents()
        url.queryItems = [URLQueryItem(name: "password", value: password)]
        var request = URLRequest(url: endpoint("/login"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        _ = try await URLSession.shared.data(for: request)
        return try await dashboard()
    }

    func dashboard() async throws -> [String: Any] {
        try await request("/api/dashboard")
    }

    func setHabit(day: String, changes: [String: Any]) async throws -> HabitMarks {
        let result = try await request("/api/habits", method: "POST", body: changes.merging(["date": day]) { current, _ in current })
        return HabitMarks(fields: result["marks"] as? [String: Any] ?? [:])
    }

    func saveSleep(day: String, minutes: Int?) async throws -> HabitMarks {
        let result = try await request("/api/sleep/\(day)", method: "PUT", body: ["sleepMinutes": minutes as Any? ?? NSNull()])
        return HabitMarks(fields: result["marks"] as? [String: Any] ?? [:])
    }

    func loadTasks() async throws -> [TodoItem] {
        let result = try await request("/api/tasks")
        let data = try JSONSerialization.data(withJSONObject: result["tasks"] ?? [])
        return try JSONDecoder().decode([TodoItem].self, from: data)
    }

    func saveTask(_ id: String, changes: [String: Any]) async throws {
        _ = try await request("/api/tasks/\(id)", method: "PATCH", body: changes)
    }

    func deleteTask(_ id: String) async throws {
        _ = try await request("/api/tasks/\(id)", method: "DELETE")
    }

    func saveSettings(_ body: [String: Any]) async throws -> [String: Any] {
        try await request("/api/settings", method: "POST", body: body)
    }

    func loadSettings() async throws -> [String: Any] {
        try await request("/api/settings")
    }

    func saveAwayDay(_ day: String, entry: AwayDay?) async throws {
        _ = try await request("/api/away/\(day)", method: "PUT", body: [
            "away": entry != nil,
            "city": entry?.city ?? "",
        ])
    }

    func saveStarredDay(_ day: String, entry: StarredDay?) async throws {
        _ = try await request("/api/starred/\(day)", method: "PUT", body: [
            "starred": entry != nil,
            "reason": entry?.reason ?? "",
        ])
    }

    private func endpoint(_ path: String) -> URL {
        URL(string: "http://\(config.piHost):\(config.piPort)\(path)")!
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: endpoint(path), timeoutInterval: 20)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(domain: "Pi", code: (response as? HTTPURLResponse)?.statusCode ?? 0,
                          userInfo: [NSLocalizedDescriptionKey: result?["error"] as? String ?? "The Pi request failed."])
        }
        guard let result else { throw URLError(.cannotParseResponse) }
        return result
    }
}
