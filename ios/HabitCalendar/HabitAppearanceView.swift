import SwiftUI

struct HabitAppearanceView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HabitAppearance

    init(appearance: HabitAppearance) {
        _draft = State(initialValue: appearance)
    }

    var body: some View {
        List {
            Section {
                ForEach(visibleHabits) { habit in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 12) {
                            HabitIcon(habit: habit, swatch: draft.swatch(for: habit))
                            TextField(habit.label, text: name(for: habit))
                                .font(.lifeLabel)
                                .accessibilityLabel("\(habit.label) display name")
                        }
                        swatches(for: habit)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(LifeTheme.panel)
                }
                .onMove { offsets, destination in
                    var habits = visibleHabits
                    habits.move(fromOffsets: offsets, toOffset: destination)
                    if store.settings.hideSmoke == true,
                       let smokeIndex = draft.habits.firstIndex(of: .smoke) {
                        habits.insert(.smoke, at: smokeIndex)
                    }
                    draft.order = habits.map(\.rawValue)
                }
            } footer: {
                Text("Names, colors, and order sync to the wall. Tap Edit to reorder.")
                    .font(.lifeCaption)
            }
        }
        .lifeListBackground()
        .navigationTitle("Habit Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                EditButton()
                Button("Save") { Task { await save() } }
                    .disabled(store.busy || draft.names.values.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).count > 40 })
            }
        }
    }

    private var visibleHabits: [Habit] {
        draft.habits.filter { $0 != .smoke || store.settings.hideSmoke != true }
    }

    private func name(for habit: Habit) -> Binding<String> {
        Binding(
            get: { draft.name(for: habit) },
            set: { draft.names[habit.rawValue] = $0 }
        )
    }

    private func swatches(for habit: Habit) -> some View {
        HStack(spacing: 0) {
            ForEach(HabitColor.allCases) { color in
                let selected = draft.swatch(for: habit) == color
                Button {
                    draft.colors[habit.rawValue] = color
                } label: {
                    Circle()
                        .fill(color.fill)
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(LifeTheme.ink)
                            }
                        }
                        .frame(width: 23, height: 23)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.rawValue.capitalized)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func save() async {
        var appearance = draft
        for habit in draft.habits {
            let value = draft.name(for: habit).trimmingCharacters(in: .whitespacesAndNewlines)
            appearance.names[habit.rawValue] = value.isEmpty || value == habit.label ? nil : value
        }
        if await store.saveHabitAppearance(appearance) { dismiss() }
    }
}
