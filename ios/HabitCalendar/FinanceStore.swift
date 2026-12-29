import Foundation
import SwiftUI

@MainActor
final class FinanceStore: ObservableObject {
    @Published private(set) var ledger = FinanceSnapshot()
    @Published private(set) var wall = FinanceWallSettings()
    @Published private(set) var enteredThrough = ""
    @Published private(set) var updated: Date?
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    let calculator = FinanceCalculator()
    private let client: FirebaseClient
    private var writing = false
    private var revision = 0

    init(client: FirebaseClient) {
        self.client = client
    }

    func refresh() async {
        guard !loading, !writing else { return }
        loading = true
        let startingRevision = revision
        defer { loading = false }
        do {
            let entries = try await client.financeRecords(FinanceEntry.self)
            let budgets = try await client.financeRecords(FinanceBudget.self)
            let bills = try await client.financeRecords(FinanceBill.self)
            let goals = try await client.financeRecords(FinanceGoal.self)
            let settings = try await client.financeWallSettings()
            let coverage = try await client.financeEnteredThrough()
            guard !Task.isCancelled, startingRevision == revision else { return }
            ledger = FinanceSnapshot(entries: entries, budgets: budgets, bills: bills, goals: goals)
            wall = settings ?? FinanceWallSettings()
            enteredThrough = coverage
            updated = Date()
            error = nil
        } catch {
            if !Task.isCancelled && startingRevision == revision { self.error = error.localizedDescription }
        }
    }

    func save(_ entry: FinanceEntry, deleting: Bool = false) async throws {
        try await write(entry, list: \.entries, deleting: deleting)
    }

    func save(_ budget: FinanceBudget, deleting: Bool = false) async throws {
        try await write(budget, list: \.budgets, deleting: deleting)
    }

    func save(_ bill: FinanceBill) async throws {
        try await write(bill, list: \.bills)
    }

    func save(_ goal: FinanceGoal, deleting: Bool = false) async throws {
        try await write(goal, list: \.goals, deleting: deleting)
    }

    func saveEnteredThrough(_ day: String) async throws {
        try await change {
            try await client.saveFinanceEnteredThrough(day)
            enteredThrough = day
        }
    }

    func saveWall(_ value: FinanceWallSettings) async throws {
        try await change { try await client.saveFinanceWall(value); wall = value }
    }

    private func write<Record: FinanceRecord>(
        _ record: Record, list: WritableKeyPath<FinanceSnapshot, [Record]>, deleting: Bool = false
    ) async throws {
        try await change {
            try await client.writeFinance(record, deleting: deleting)
            var records = ledger[keyPath: list]
            records.removeAll { $0.id == record.id }
            if !deleting { records.append(record) }
            ledger[keyPath: list] = records
        }
    }

    private func change(_ operation: () async throws -> Void) async throws {
        guard !writing else {
            throw NSError(domain: "Finance", code: 1, userInfo: [NSLocalizedDescriptionKey: "A finance change is already saving. Try again shortly."])
        }
        writing = true
        revision += 1
        defer { writing = false }
        try await operation()
    }
}
