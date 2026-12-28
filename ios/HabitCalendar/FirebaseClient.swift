import Foundation

final class FirebaseClient {
    let config: AppConfig
    private var idToken: String?
    private var refreshToken: String?

    init(config: AppConfig) {
        self.config = config
    }

    var signedIn: Bool { idToken != nil }

    func signIn(email: String, password: String) async throws {
        var request = URLRequest(url: URL(string: "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=\(config.apiKey)")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "email": email,
            "password": password,
            "returnSecureToken": true,
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.throwIfNeeded(response, data)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        idToken = json["idToken"] as? String
        refreshToken = json["refreshToken"] as? String
        UserDefaults.standard.set(email, forKey: "email")
    }

    func signOut() {
        idToken = nil
        refreshToken = nil
    }

    func loadHabits() async throws -> [String: HabitMarks] {
        let docs = try await listDocuments("habitDays")
        var days: [String: HabitMarks] = [:]
        for doc in docs {
            let name = (doc["name"] as? String)?.split(separator: "/").last.map(String.init) ?? ""
            let fields = decodeFields(doc["fields"] as? [String: Any] ?? [:])
            var marks = HabitMarks()
            marks.workout = fields["workout"] as? Bool ?? false
            marks.read = fields["read"] as? Bool ?? false
            marks.drink = fields["drink"] as? Bool ?? false
            marks.smoke = fields["smoke"] as? Bool ?? false
            days[name] = marks
        }
        return days
    }

    func saveHabitDay(_ day: String, marks: HabitMarks) async throws {
        let body: [String: Any] = [
            "fields": [
                "workout": ["booleanValue": marks.workout],
                "read": ["booleanValue": marks.read],
                "drink": ["booleanValue": marks.drink],
                "smoke": ["booleanValue": marks.smoke],
            ]
        ]
        try await patch("habitDays/\(day)", body: body)
    }

    func loadSettings() async throws -> DisplaySettings {
        guard let doc = try await getDocument("settings/app") else {
            return DisplaySettings()
        }
        let fields = decodeFields(doc["fields"] as? [String: Any] ?? [:])
        var settings = DisplaySettings()
        settings.look = fields["look"] as? String ?? "month"
        settings.darkMode = fields["darkMode"] as? Bool ?? true
        settings.displayOn = fields["displayOn"] as? Bool ?? true
        if let windows = fields["defaultWindows"] as? [[String: Any]] {
            settings.defaultWindows = windows.map {
                DisplayWindow(
                    start: $0["start"] as? String ?? "00:00",
                    end: $0["end"] as? String ?? "07:00",
                    action: $0["action"] as? String ?? "off"
                )
            }
        }
        if let overrides = fields["dayOverrides"] as? [String: Any] {
            var parsed: [String: DayOverride] = [:]
            for (day, raw) in overrides {
                guard let item = raw as? [String: Any] else { continue }
                var windows: [DisplayWindow]?
                if let list = item["windows"] as? [[String: Any]] {
                    windows = list.map {
                        DisplayWindow(
                            start: $0["start"] as? String ?? "00:00",
                            end: $0["end"] as? String ?? "07:00",
                            action: $0["action"] as? String ?? "off"
                        )
                    }
                }
                parsed[day] = DayOverride(mode: item["mode"] as? String ?? "default", windows: windows)
            }
            settings.dayOverrides = parsed
        }
        return settings
    }

    func saveSettings(_ settings: DisplaySettings) async throws {
        let windows = settings.defaultWindows.map {
            ["start": $0.start, "end": $0.end, "action": $0.action]
        }
        var overrides: [String: Any] = [:]
        for (day, item) in settings.dayOverrides {
            var value: [String: Any] = ["mode": item.mode]
            if let list = item.windows {
                value["windows"] = list.map { ["start": $0.start, "end": $0.end, "action": $0.action] }
            }
            overrides[day] = value
        }
        let body: [String: Any] = [
            "fields": [
                "look": ["stringValue": settings.look],
                "darkMode": ["booleanValue": settings.darkMode],
                "displayOn": ["booleanValue": settings.displayOn],
                "defaultWindows": encodeArray(windows),
                "dayOverrides": encodeMap(overrides),
            ]
        ]
        try await patch("settings/app", body: body)
    }

    func loadCalendar() async throws -> [CalendarEvent] {
        guard let doc = try await getDocument("calendar/snapshot") else { return [] }
        let fields = decodeFields(doc["fields"] as? [String: Any] ?? [:])
        guard let json = fields["eventsJson"] as? String, let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([CalendarEvent].self, from: data)) ?? []
    }

    private func documentsURL(_ path: String) -> URL {
        URL(string: "https://firestore.googleapis.com/v1/projects/\(config.projectId)/databases/(default)/documents/\(path)")!
    }

    private func authorized(_ url: URL, method: String, body: Data? = nil) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let idToken {
            request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body
        let result = try await URLSession.shared.data(for: request)
        if let http = result.1 as? HTTPURLResponse, http.statusCode == 401 {
            try await refresh()
            request.setValue("Bearer \(idToken ?? "")", forHTTPHeaderField: "Authorization")
            return try await URLSession.shared.data(for: request)
        }
        return result
    }

    private func refresh() async throws {
        guard let refreshToken else { throw URLError(.userAuthenticationRequired) }
        var request = URLRequest(url: URL(string: "https://securetoken.googleapis.com/v1/token?key=\(config.apiKey)")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = "grant_type=refresh_token&refresh_token=\(refreshToken)".data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Self.throwIfNeeded(response, data)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        idToken = json["id_token"] as? String
        self.refreshToken = json["refresh_token"] as? String ?? refreshToken
    }

    private func listDocuments(_ collection: String) async throws -> [[String: Any]] {
        var docs: [[String: Any]] = []
        var token: String?
        repeat {
            var components = URLComponents(url: documentsURL(collection), resolvingAgainstBaseURL: false)!
            var items = [URLQueryItem(name: "pageSize", value: "300")]
            if let token { items.append(URLQueryItem(name: "pageToken", value: token)) }
            components.queryItems = items
            let (data, response) = try await authorized(components.url!, method: "GET")
            if let http = response as? HTTPURLResponse, http.statusCode == 404 { return docs }
            try Self.throwIfNeeded(response, data)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            docs.append(contentsOf: json["documents"] as? [[String: Any]] ?? [])
            token = json["nextPageToken"] as? String
        } while token != nil
        return docs
    }

    private func getDocument(_ path: String) async throws -> [String: Any]? {
        let (data, response) = try await authorized(documentsURL(path), method: "GET")
        if let http = response as? HTTPURLResponse, http.statusCode == 404 { return nil }
        try Self.throwIfNeeded(response, data)
        return try JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func patch(_ path: String, body: [String: Any]) async throws {
        let payload = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await authorized(documentsURL(path), method: "PATCH", body: payload)
        try Self.throwIfNeeded(response, data)
    }

    private func decodeFields(_ fields: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, raw) in fields {
            result[key] = decodeValue(raw)
        }
        return result
    }

    private func decodeValue(_ raw: Any) -> Any {
        guard let field = raw as? [String: Any] else { return raw }
        if let value = field["booleanValue"] { return value }
        if let value = field["stringValue"] { return value }
        if let value = field["integerValue"] { return value }
        if let array = field["arrayValue"] as? [String: Any] {
            let values = array["values"] as? [Any] ?? []
            return values.map(decodeValue)
        }
        if let map = field["mapValue"] as? [String: Any] {
            return decodeFields(map["fields"] as? [String: Any] ?? [:])
        }
        return NSNull()
    }

    private func encodeArray(_ items: [[String: String]]) -> [String: Any] {
        [
            "arrayValue": [
                "values": items.map { item in
                    [
                        "mapValue": [
                            "fields": [
                                "start": ["stringValue": item["start"] ?? ""],
                                "end": ["stringValue": item["end"] ?? ""],
                                "action": ["stringValue": item["action"] ?? "off"],
                            ]
                        ]
                    ]
                }
            ]
        ]
    }

    private func encodeMap(_ overrides: [String: Any]) -> [String: Any] {
        var fields: [String: Any] = [:]
        for (day, raw) in overrides {
            guard let item = raw as? [String: Any] else { continue }
            var inner: [String: Any] = [
                "mode": ["stringValue": item["mode"] as? String ?? "default"]
            ]
            if let windows = item["windows"] as? [[String: String]] {
                inner["windows"] = encodeArray(windows)
            }
            fields[day] = ["mapValue": ["fields": inner]]
        }
        return ["mapValue": ["fields": fields]]
    }

    private static func throwIfNeeded(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) else { return }
        let message = String(data: data, encoding: .utf8) ?? "request failed"
        throw NSError(domain: "Firebase", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
