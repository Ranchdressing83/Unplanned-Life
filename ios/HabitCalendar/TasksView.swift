import SwiftUI

struct TasksView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editing: TaskDraft?
    @State private var deleting: TodoItem?

    private var sorted: [TodoItem] {
        store.tasks.sorted {
            let left = $0.dueDate ?? "9999-12-31"
            let right = $1.dueDate ?? "9999-12-31"
            if left != right { return left < right }
            let titleOrder = $0.title.localizedCaseInsensitiveCompare($1.title)
            if titleOrder != .orderedSame { return titleOrder == .orderedAscending }
            return $0.id < $1.id
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if sorted.isEmpty {
                    Text("No tasks yet.").foregroundStyle(.secondary)
                }
                ForEach(TaskGroup.allCases) { group in
                    let tasks = sorted.filter { TaskGroup.group(for: $0, today: store.today) == group }
                    if !tasks.isEmpty {
                        Section(group.rawValue) {
                            ForEach(tasks, content: row)
                        }
                    }
                }
            }
            .navigationTitle("Tasks")
            .refreshable { await store.refresh() }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = TaskDraft() } label: { Label("Add Task", systemImage: "plus") }
                        .disabled(store.busy)
                }
            }
            .sheet(item: $editing) { TaskEditor(draft: $0) }
            .confirmationDialog("Delete task?", isPresented: Binding(
                get: { deleting != nil },
                set: { if !$0 { deleting = nil } }
            ), presenting: deleting) { task in
                Button("Delete \(task.title)", role: .destructive) {
                    Task { await store.deleteTask(task) }
                }
            }
        }
    }

    private func row(_ task: TodoItem) -> some View {
        HStack {
            Button {
                Task { await store.toggleTask(task) }
            } label: {
                Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                    .imageScale(.large)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(task.completed ? "Reopen \(task.title)" : "Complete \(task.title)")
            Button {
                editing = TaskDraft(task: task)
            } label: {
                VStack(alignment: .leading) {
                    Text(task.title)
                        .foregroundStyle(.primary)
                        .strikethrough(task.completed)
                    if let due = task.dueDate {
                        Text(EasternTime.dayLabel(due)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit task")
        }
        .disabled(store.busy)
        .swipeActions(allowsFullSwipe: false) {
            Button(role: .destructive) { deleting = task } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

private struct TaskDraft: Identifiable {
    var id: String
    var title: String
    var date: Date
    var hasDate: Bool
    let creating: Bool

    init(task: TodoItem? = nil) {
        id = task?.id ?? UUID().uuidString.lowercased()
        title = task?.title ?? ""
        date = task?.dueDate.flatMap(EasternTime.date) ?? Date()
        hasDate = task?.dueDate != nil
        creating = task == nil
    }
}

private struct TaskEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var draft: TaskDraft

    var body: some View {
        NavigationStack {
            Form {
                TextField("Task title", text: $draft.title)
                Toggle("Due date", isOn: $draft.hasDate)
                if draft.hasDate {
                    DatePicker("Due", selection: $draft.date, displayedComponents: .date)
                        .environment(\.calendar, EasternTime.calendar)
                        .environment(\.timeZone, EasternTime.zone)
                }
                if !store.status.isEmpty { Text(store.status).foregroundStyle(.red) }
            }
            .navigationTitle(draft.creating ? "New Task" : "Edit Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            let due = draft.hasDate ? EasternTime.key(draft.date) : nil
                            if await store.saveTask(id: draft.id, title: draft.title, dueDate: due, creating: draft.creating) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(store.busy || !(1...160).contains(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).count))
                }
            }
        }
    }
}
