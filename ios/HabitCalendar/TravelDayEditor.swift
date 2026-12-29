import SwiftUI

struct TravelDayEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var date: Date
    @State private var city = ""

    private var day: String { EasternTime.key(date) }
    private var trimmedCity: String { city.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, displayedComponents: .date)
                TextField("City (optional)", text: $city)
                    .textInputAutocapitalization(.words)
                if !store.status.isEmpty {
                    Text(store.status).foregroundStyle(.red)
                }
            }
            .lifeListBackground()
            .environment(\.calendar, EasternTime.calendar)
            .environment(\.timeZone, EasternTime.zone)
            .navigationTitle("Add Travel Day")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: loadCity)
            .onChange(of: day) { _ in loadCity() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            if await store.saveAwayDay(day, away: true, city: trimmedCity) { dismiss() }
                        }
                    }
                    .disabled(store.busy || trimmedCity.unicodeScalars.count > 80)
                }
            }
        }
    }

    private func loadCity() {
        city = store.awayDays[day]?.city ?? ""
    }
}
