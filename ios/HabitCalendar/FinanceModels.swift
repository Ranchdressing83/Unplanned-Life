import Foundation
import JavaScriptCore

protocol FinanceRecord: Codable, Identifiable where ID == String {
    static var collection: String { get }
}

struct FinanceEntry: FinanceRecord {
    static let collection = "entries"
    let id: String
    var type = "expense"
    var category = ""
    var cents = 0
    var day = EasternTime.today
    var note = ""
    var billId = ""
    var billMonth = ""

    func nextExpense() -> FinanceEntry {
        FinanceEntry(id: UUID().uuidString.lowercased(), category: category, day: day)
    }
}

struct FinanceBudget: FinanceRecord {
    static let collection = "budgets"
    let id: String
    var scope: String
    var period: String
    var month: String
    var cents: Int
}

struct FinanceBill: FinanceRecord {
    static let collection = "bills"
    let id: String
    var name = ""
    var cents = 0
    var dueDay = 1
    var startMonth = FinanceDates.currentMonth
    var endMonth = ""

    func applies(to month: String) -> Bool {
        startMonth <= month && (endMonth.isEmpty || month <= endMonth)
    }
}

struct FinanceGoal: FinanceRecord {
    static let collection = "goals"
    let id: String
    var year: String
    var kind: String
    var cents: Int
}

struct FinanceWallSettings: Codable, Equatable {
    var enabled = false
    var month = FinanceDates.currentMonth
    var filter = "overall"
    var view = "overview"
    var period = "month"
    var grouping = "group"

    private enum CodingKeys: String, CodingKey {
        case enabled, month, filter, view, period, grouping
    }

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
        month = try values.decodeIfPresent(String.self, forKey: .month) ?? month
        filter = try values.decodeIfPresent(String.self, forKey: .filter) ?? filter
        view = try values.decodeIfPresent(String.self, forKey: .view) ?? view
        period = try values.decodeIfPresent(String.self, forKey: .period) ?? period
        grouping = try values.decodeIfPresent(String.self, forKey: .grouping) ?? grouping
    }
}

struct FinanceSnapshot: Codable {
    var entries: [FinanceEntry] = []
    var budgets: [FinanceBudget] = []
    var bills: [FinanceBill] = []
    var goals: [FinanceGoal] = []
}

struct FinanceSummary: Decodable {
    struct Limit: Decodable {
        var cents: Int
        var recurring: Bool
    }

    struct Goal: Decodable {
        var contributed: Int
        var target: Int?
    }

    var overall: Int
    var budget: Limit?
    var cash: Int
    var paidBills: Int
    var upcoming: Int
    var totals: [String: Int]
    var groupTotals: [String: Int]
    var categoryBudgets: [String: Limit?]
    var groupBudgets: [String: Limit?]
    var goal: [String: Goal]
    var firstMonth: String

    func comparison(for scope: String) -> (Int, Limit?) {
        if scope == "overall" { return (overall, budget) }
        if let amount = groupTotals[scope] { return (amount, groupBudgets[scope] ?? nil) }
        return (totals[scope] ?? 0, categoryBudgets[scope] ?? nil)
    }
}

enum FinanceDates {
    static var currentMonth: String { String(EasternTime.today.prefix(7)) }

    static func month(_ date: Date) -> String { String(EasternTime.key(date).prefix(7)) }

    static func date(_ month: String) -> Date {
        EasternTime.date(month + "-01") ?? Date()
    }

    static func offset(_ month: String, by distance: Int) -> String {
        guard let target = EasternTime.calendar.date(byAdding: .month, value: distance, to: date(month)) else { return month }
        return self.month(target)
    }

    static func enteredThroughLabel(_ day: String) -> String {
        guard let date = EasternTime.date(day) else { return "Entered through · Not set" }
        let formatter = DateFormatter()
        formatter.timeZone = EasternTime.zone
        formatter.setLocalizedDateFormatFromTemplate("MMMdyyyy")
        return "Entered through " + formatter.string(from: date)
    }

    static func label(_ month: String) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = EasternTime.calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMyyyy")
        return formatter.string(from: date(month))
    }
}

enum FinanceMoney {
    static func label(_ cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "USD"))
    }

    static func input(_ cents: Int) -> String {
        String(format: "%d.%02d", cents / 100, cents % 100)
    }

    static func cents(_ amount: String) -> Int? {
        let input = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = input.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        guard normalized.range(of: #"^[0-9]{1,7}(\.[0-9]{0,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), value > 0 else { return nil }
        return NSDecimalNumber(decimal: value * 100).intValue
    }
}

@MainActor
final class FinanceCalculator {
    private let context: JSContext?

    init() {
        guard let url = Bundle.main.url(forResource: "money", withExtension: "mjs"),
              let source = try? String(contentsOf: url, encoding: .utf8),
              let context = JSContext() else {
            self.context = nil
            return
        }
        // This loads calculation functions only. All views and data access are native.
        let script = source.replacingOccurrences(of: "(?m)^export ", with: "", options: .regularExpression)
        context.evaluateScript(script)
        self.context = context.exception == nil ? context : nil
    }

    var scopes: [String] { evaluate("JSON.stringify(options().map(([value]) => value))") ?? [] }
    var categories: [String] { evaluate("JSON.stringify(categories)") ?? [] }
    var groups: [String: [String]] { evaluate("JSON.stringify(groups)") ?? [:] }
    lazy var chartColors: [String: String] = evaluate("JSON.stringify(chartColors)") ?? [:]

    func charts(_ snapshot: FinanceSnapshot, month: String, period: String, grouping: String, today: String) -> FinanceCharts? {
        guard let context, let encoded = try? JSONEncoder().encode(snapshot),
              let json = String(data: encoded, encoding: .utf8) else { return nil }
        context.setObject(json, forKeyedSubscript: "ledgerJSON" as NSString)
        context.setObject(month, forKeyedSubscript: "reviewMonth" as NSString)
        context.setObject(today, forKeyedSubscript: "easternToday" as NSString)
        context.setObject(period, forKeyedSubscript: "chartPeriod" as NSString)
        context.setObject(grouping, forKeyedSubscript: "chartGrouping" as NSString)
        return evaluate("JSON.stringify(chartSnapshot(JSON.parse(ledgerJSON), { month: reviewMonth, period: chartPeriod, grouping: chartGrouping, today: easternToday }))")
    }


    func summary(_ snapshot: FinanceSnapshot, month: String, today: String) -> FinanceSummary? {
        guard let context, let encoded = try? JSONEncoder().encode(snapshot),
              let json = String(data: encoded, encoding: .utf8) else { return nil }
        context.setObject(json, forKeyedSubscript: "ledgerJSON" as NSString)
        context.setObject(month, forKeyedSubscript: "reviewMonth" as NSString)
        context.setObject(today, forKeyedSubscript: "easternToday" as NSString)
        return evaluate("JSON.stringify(summarize(JSON.parse(ledgerJSON), reviewMonth, easternToday))")
    }

    private func evaluate<Result: Decodable>(_ expression: String) -> Result? {
        guard let string = context?.evaluateScript(expression)?.toString() else { return nil }
        return try? JSONDecoder().decode(Result.self, from: Data(string.utf8))
    }
}

struct FinanceCharts: Decodable {
    struct Slice: Decodable, Identifiable {
        let label: String
        let cents: Int
        var id: String { label }
    }

    struct Budget: Decodable, Identifiable {
        let scope: String
        let limit: Int
        let spent: Int
        let coveredMonths: Int
        var id: String { scope }
        var portion: Double { limit > 0 ? Double(spent) / Double(limit) : 0 }
        var title: String { scope == "overall" ? "Overall spending" : scope }
    }

    struct Point: Decodable {
        let day: Int
        let cents: Int
    }

    let slices: [Slice]
    let budgetRows: [Budget]
    let trend: [Point]
    let dayCount: Int
    let recurring: Int
    let groupTotals: [String: Int]
    let wealth: [String: Int]
    let income: Int
    let cash: Int
}
