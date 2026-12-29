import Foundation
import CoreFoundation

final class FirebaseClient {
    let config: AppConfig
    private var idToken: String?
    private var refreshToken: String?
    private var userID: String?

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
        userID = json["localId"] as? String
        refreshToken = json["refreshToken"] as? String
        UserDefaults.standard.set(email, forKey: "email")
    }

    func signOut() {
        idToken = nil
        refreshToken = nil
        userID = nil
    }

    func loadHabits() async throws -> [String: HabitMarks] {
        let docs = try await listDocuments("habitDays")
        var days: [String: HabitMarks] = [:]
        for doc in docs {
            let name = (doc["name"] as? String)?.split(separator: "/").last.map(String.init) ?? ""
            let fields = decodeFields(doc["fields"] as? [String: Any] ?? [:])
            if EasternTime.date(name) != nil {
                days[name] = HabitMarks(fields: fields)
            }
        }
        return days
    }

    func saveDay(_ day: String, changes: [String: Any]) async throws {
        let url = documentsURL(":commit", documentOperation: true)
        let name = "projects/\(config.projectId)/databases/(default)/documents/habitDays/\(day)"
        let writes: [[String: Any]] = [[
            "update": ["name": name, "fields": changes.mapValues(encodeScalar)],
            "updateMask": ["fieldPaths": Array(changes.keys)],
            "updateTransforms": [["fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"]],
        ]]
        let body = try JSONSerialization.data(withJSONObject: ["writes": writes])
        let (data, response) = try await authorized(url, method: "POST", body: body)
        try Self.throwIfNeeded(response, data)
    }

    func loadTasks() async throws -> [TodoItem] {
        try await listDocuments("tasks").compactMap { doc in
            guard let id = (doc["name"] as? String)?.split(separator: "/").last,
                  let raw = doc["fields"] as? [String: Any] else { return nil }
            let fields = decodeFields(raw)
            guard let title = fields["title"] as? String,
                  let completed = fields["completed"] as? Bool else { return nil }
            return TodoItem(id: String(id), title: title, dueDate: fields["dueDate"] as? String, completed: completed)
        }
    }

    func saveTask(_ id: String, changes: [String: Any]) async throws {
        try await patch("tasks/\(id)", body: ["fields": changes.mapValues(encodeScalar)], mask: Array(changes.keys))
    }

    func deleteTask(_ id: String) async throws {
        let (data, response) = try await authorized(documentsURL("tasks/\(id)"), method: "DELETE")
        if (response as? HTTPURLResponse)?.statusCode != 404 {
            try Self.throwIfNeeded(response, data)
        }
    }

    func loadSettings() async throws -> DisplaySettings {
        guard let doc = try await getDocument("settings/app") else {
            return DisplaySettings()
        }
        let fields = decodeFields(doc["fields"] as? [String: Any] ?? [:])
        var settings = DisplaySettings()
        settings.look = fields["look"] as? String ?? "month"
        settings.darkMode = fields["darkMode"] as? Bool ?? settings.darkMode
        settings.hideSmoke = fields["hideSmoke"] as? Bool
        settings.showWallTasks = fields["showWallTasks"] as? Bool
        settings.followPhoneTheme = fields["followPhoneTheme"] as? Bool
        settings.phoneDarkMode = fields["phoneDarkMode"] as? Bool
        settings.displayOn = fields["displayOn"] as? Bool ?? true
        settings.displayOnUntil = fields["displayOnUntil"] as? String
        if let appearance = fields["habitAppearance"] as? [String: Any],
           let encoded = try? JSONSerialization.data(withJSONObject: appearance) {
            settings.habitAppearance = try? JSONDecoder().decode(HabitAppearance.self, from: encoded)
        }
        if let windows = displayWindows(fields["defaultWindows"]) {
            settings.defaultWindows = windows
        }
        if let weekly = fields["weeklyWindows"] as? [String: Any] {
            settings.weeklyWindows = weekly.compactMapValues { displayWindows($0) }
        }
        if let overrides = fields["dayOverrides"] as? [String: Any] {
            var parsed: [String: DayOverride] = [:]
            for (day, raw) in overrides {
                guard let item = raw as? [String: Any] else { continue }
                parsed[day] = DayOverride(
                    mode: item["mode"] as? String ?? "default", windows: displayWindows(item["windows"])
                )
            }
            settings.dayOverrides = parsed
        }
        return settings
    }

    private func displayWindows(_ raw: Any?) -> [DisplayWindow]? {
        (raw as? [[String: Any]])?.map {
            DisplayWindow(
                start: $0["start"] as? String ?? "00:00",
                end: $0["end"] as? String ?? "07:00",
                action: $0["action"] as? String ?? "off"
            )
        }
    }

    func saveDisplayPreferences(_ values: [String: Any]) async throws {
        try await patch("settings/app", body: ["fields": values.mapValues { encodeScalar($0) }], mask: Array(values.keys))
    }

    func loadAwayDays() async throws -> [String: AwayDay] {
        try await loadDayText(in: "awayDays", field: "city").mapValues(AwayDay.init(city:))
    }

    func loadStarredDays() async throws -> [String: StarredDay] {
        try await loadDayText(in: "starredDays", field: "reason").mapValues(StarredDay.init(reason:))
    }

    private func loadDayText(in collection: String, field: String) async throws -> [String: String] {
        var days: [String: String] = [:]
        for doc in try await listDocuments(collection) {
            guard let day = (doc["name"] as? String)?.split(separator: "/").last,
                  let fields = doc["fields"] as? [String: Any],
                  let text = decodeFields(fields)[field] as? String else { continue }
            days[String(day)] = text
        }
        return days
    }

    func saveAwayDay(_ day: String, entry: AwayDay?) async throws {
        try await saveDayText("awayDays/\(day)", field: "city", text: entry?.city)
    }

    func saveStarredDay(_ day: String, entry: StarredDay?) async throws {
        try await saveDayText("starredDays/\(day)", field: "reason", text: entry?.reason)
    }

    private func saveDayText(_ path: String, field: String, text: String?) async throws {
        if let text {
            try await patch(path, body: ["fields": [field: encodeScalar(text)]], mask: [field])
        } else {
            let (data, response) = try await authorized(documentsURL(path), method: "DELETE")
            if (response as? HTTPURLResponse)?.statusCode != 404 {
                try Self.throwIfNeeded(response, data)
            }
        }
    }

    func saveHabitAppearance(_ appearance: HabitAppearance) async throws {
        let names = appearance.names.mapValues { encodeScalar($0) }
        let colors = appearance.colors.mapValues { encodeScalar($0.rawValue) }
        let order = appearance.order.map { encodeScalar($0) }
        let value: [String: Any] = [
            "mapValue": ["fields": [
                "names": ["mapValue": ["fields": names]],
                "colors": ["mapValue": ["fields": colors]],
                "order": ["arrayValue": ["values": order]],
            ]],
        ]
        try await patch(
            "settings/app", body: ["fields": ["habitAppearance": value]], mask: ["habitAppearance"]
        )
    }

    func saveDisplayPower(on: Bool, until: String) async throws {
        let fields = ["displayOn": encodeScalar(on), "displayOnUntil": encodeScalar(until)]
        try await patch("settings/app", body: ["fields": fields], mask: Array(fields.keys))
    }

    func saveHours(day: String, override: DayOverride?) async throws {
        var overrides: [String: Any] = [:]
        if let override {
            var value: [String: Any] = ["mode": override.mode]
            if let windows = override.windows {
                value["windows"] = windows.map { ["start": $0.start, "end": $0.end, "action": $0.action] }
            }
            overrides[day] = value
        }
        try await patch(
            "settings/app", body: ["fields": ["dayOverrides": encodeMap(overrides)]],
            mask: ["dayOverrides.`\(day)`"]
        )
    }

    func saveWeeklyHours(_ weekday: DisplayWeekday, windows: [DisplayWindow]?) async throws {
        let values = windows.map { [weekday.rawValue: encodeArray($0.map(\.fields))] } ?? [:]
        let fields = ["weeklyWindows": ["mapValue": ["fields": values]]]
        try await patch(
            "settings/app", body: ["fields": fields], mask: ["weeklyWindows.\(weekday.rawValue)"]
        )
    }

    func loadCalendar() async throws -> CalendarSnapshot {
        guard let doc = try await getDocument("calendar/snapshot") else { return CalendarSnapshot() }
        let fields = decodeFields(doc["fields"] as? [String: Any] ?? [:])
        let data = Data((fields["eventsJson"] as? String ?? "[]").utf8)
        return CalendarSnapshot(
            events: (try? JSONDecoder().decode([CalendarEvent].self, from: data)) ?? [],
            yearEventDates: Set(fields["yearEventDates"] as? [String] ?? [])
        )
    }

    private func documentsURL(_ path: String, documentOperation: Bool = false) -> URL {
        let root = "https://firestore.googleapis.com/v1/projects/\(config.projectId)/databases/(default)/documents"
        return URL(string: root + (documentOperation ? path : "/" + path))!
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

    private func patch(_ path: String, body: [String: Any], mask: [String]) async throws {
        var components = URLComponents(url: documentsURL(path), resolvingAgainstBaseURL: false)!
        components.queryItems = mask.map { URLQueryItem(name: "updateMask.fieldPaths", value: $0) }
        let payload = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await authorized(components.url!, method: "PATCH", body: payload)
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
        if let value = field["integerValue"] as? String, let integer = Int(value) { return integer }
        if let array = field["arrayValue"] as? [String: Any] {
            let values = array["values"] as? [Any] ?? []
            return values.map(decodeValue)
        }
        if let map = field["mapValue"] as? [String: Any] {
            return decodeFields(map["fields"] as? [String: Any] ?? [:])
        }
        return NSNull()
    }

    private func encodeScalar(_ value: Any) -> [String: Any] {
        if let value = value as? Bool { return ["booleanValue": value] }
        if let value = value as? Int { return ["integerValue": String(value)] }
        if let value = value as? String { return ["stringValue": value] }
        return ["nullValue": NSNull()]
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

extension FirebaseClient {
    private func financePath(_ suffix: String) throws -> String {
        guard let userID, signedIn else { throw URLError(.userAuthenticationRequired) }
        return "finance/\(userID)/\(suffix)"
    }

    private func decodeFinance<Record: Decodable>(_ document: [String: Any], as: Record.Type) throws -> Record {
        var fields = decodeFields(document["fields"] as? [String: Any] ?? [:])
        fields["id"] = (document["name"] as? String)?.split(separator: "/").last.map(String.init)
        let json = try JSONSerialization.data(withJSONObject: fields)
        return try JSONDecoder().decode(Record.self, from: json)
    }

    func financeRecords<Record: FinanceRecord>(_ type: Record.Type) async throws -> [Record] {
        let path = try financePath(type.collection)
        return try await listDocuments(path).map { try decodeFinance($0, as: type) }
    }

    func financeWallSettings() async throws -> FinanceWallSettings? {
        guard let document = try await getDocument(financePath("config/wall")) else { return nil }
        return try decodeFinance(document, as: FinanceWallSettings.self)
    }

    func financeEnteredThrough() async throws -> String {
        guard let document = try await getDocument(financePath("config/coverage")) else { return "" }
        let fields = decodeFields(document["fields"] as? [String: Any] ?? [:])
        return fields["through"] as? String ?? ""
    }

    func saveFinanceEnteredThrough(_ day: String) async throws {
        let path = try financePath("config/coverage")
        try await commitFinance(path: path, fields: ["through": encodeFinanceScalar(day)], timestampRecord: false)
    }

    func writeFinance<Record: FinanceRecord>(_ record: Record, deleting: Bool = false) async throws {
        let path = try financePath("\(Record.collection)/\(record.id)")
        var fields = try financeFields(record)
        fields.removeValue(forKey: "id")
        try await commitFinance(path: path, fields: deleting ? nil : fields.mapValues(encodeFinanceScalar))
    }

    private func commitFinance(path: String, fields: [String: Any]?, timestampRecord: Bool = true) async throws {
        let base = "projects/\(config.projectId)/databases/(default)/documents/"
        let timestamp = ["fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"]
        var recordWrite: [String: Any]
        if let fields {
            recordWrite = ["update": ["name": base + path, "fields": fields]]
            if timestampRecord { recordWrite["updateTransforms"] = [timestamp] }
        } else {
            recordWrite = ["delete": base + path]
        }
        let revisionWrite: [String: Any] = [
            "update": ["name": base + (try financePath("config/revision")), "fields": [:]],
            "updateTransforms": [timestamp],
        ]
        let body = try JSONSerialization.data(withJSONObject: ["writes": [recordWrite, revisionWrite]])
        let (data, response) = try await authorized(documentsURL(":commit", documentOperation: true), method: "POST", body: body)
        try Self.throwIfNeeded(response, data)
    }

    func saveFinanceWall(_ settings: FinanceWallSettings) async throws {
        let fields = try financeFields(settings)
        try await patch(financePath("config/wall"), body: ["fields": fields.mapValues(encodeFinanceScalar)], mask: Array(fields.keys))
    }

    private func encodeFinanceScalar(_ value: Any) -> [String: Any] {
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return ["booleanValue": number.boolValue] }
            return ["integerValue": number.stringValue]
        }
        return encodeScalar(value)
    }

    private func financeFields<Value: Encodable>(_ value: Value) throws -> [String: Any] {
        guard let fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any] else {
            throw EncodingError.invalidValue(value, .init(codingPath: [], debugDescription: "Expected finance record fields."))
        }
        return fields
    }
}
