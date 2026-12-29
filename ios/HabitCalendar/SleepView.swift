import SwiftUI

struct SleepView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editing: SelectedDay?

    var body: some View {
        NavigationStack {
            List {
                Section("Last 7 Days") {
                    if let weekly = store.weeklySleep {
                        LabeledContent("Average sleep", value: duration(weekly.average))
                        Text("\(weekly.nights) of 7 nights recorded")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No sleep recorded in the last 7 days.").foregroundStyle(.secondary)
                    }
                }
                Section("History") {
                    if store.sleepHistory.isEmpty {
                        Text("No sleep entries yet.").foregroundStyle(.secondary)
                    }
                    ForEach(store.sleepHistory, id: \.day) { entry in
                        Button {
                            editing = SelectedDay(id: entry.day)
                        } label: {
                            LabeledContent(EasternTime.dayLabel(entry.day), value: duration(entry.minutes))
                        }
                    }
                }
            }
            .navigationTitle("Sleep")
            .refreshable { await store.refresh() }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = SelectedDay(id: store.today) } label: {
                        Label("Log Sleep", systemImage: "plus")
                    }
                    .disabled(store.busy)
                }
            }
            .sheet(item: $editing) { entry in
                SleepEditor(date: EasternTime.date(entry.id) ?? Date())
            }
        }
    }
}

private struct SleepEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var date: Date
    @State private var hours = 0
    @State private var minutes = 0
    @State private var confirmRemoval = false

    private var day: String { EasternTime.key(date) }
    private var total: Int { hours * 60 + minutes }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Wake-up date", selection: $date, in: ...Date(), displayedComponents: .date)
                    HStack(spacing: 0) {
                        Picker("Hours", selection: $hours) {
                            ForEach(0...24, id: \.self) { Text("\($0) h").tag($0) }
                        }
                        Picker("Minutes", selection: $minutes) {
                            ForEach(0...59, id: \.self) { Text("\($0) min").tag($0) }
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 130)
                } footer: {
                    Text("Record sleep under the date you woke up.")
                }
                if store.marks(on: day).sleepMinutes != nil {
                    Button("Remove Entry", role: .destructive) { confirmRemoval = true }
                }
                if !store.status.isEmpty { Text(store.status).foregroundStyle(.red) }
            }
            .navigationTitle("Log Sleep")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: load)
            .onChange(of: day) { _ in load() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(total) }
                        .disabled(store.busy || !(1...1440).contains(total))
                }
            }
            .confirmationDialog("Remove this sleep entry?", isPresented: $confirmRemoval) {
                Button("Remove Entry", role: .destructive) { save(nil) }
            }
            .environment(\.calendar, EasternTime.calendar)
            .environment(\.timeZone, EasternTime.zone)
        }
    }

    private func load() {
        let recorded = store.marks(on: day).sleepMinutes ?? 0
        hours = recorded / 60
        minutes = recorded % 60
    }

    private func save(_ minutes: Int?) {
        Task {
            if await store.saveSleep(day: day, minutes: minutes) { dismiss() }
        }
    }
}

private func duration(_ minutes: Int) -> String {
    "\(minutes / 60)h \(minutes % 60)m"
}
