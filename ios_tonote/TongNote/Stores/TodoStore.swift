import Combine
import Foundation

@MainActor
final class TodoStore: ObservableObject {
    static let shared = TodoStore()

    @Published private(set) var todos: [Todo] = []

    private let storage = TongStorage.shared
    private let cursors = SyncCursorStore.shared
    private let syncEngine = SyncEngine.shared

    private init() {}

    var overdueCount: Int {
        todos.filter { !$0.purged && isOverdue($0) }.count
    }

    var active: [Todo] {
        todos
            .filter { !$0.purged }
            .sorted { lhs, rhs in compare(lhs, rhs) }
    }

    func todo(id: String) -> Todo? {
        todos.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })
    }

    func isOverdue(_ todo: Todo) -> Bool {
        if todo.status == TodoStatus.done || todo.status == TodoStatus.terminated {
            return false
        }
        guard let planned = ISO8601.date(from: todo.plannedAt) else { return false }
        return Calendar.current.startOfDay(for: planned) < Calendar.current.startOfDay(for: Date())
    }

    private func markChanged(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        for id in ids {
            cursors.markDirty(id, isTodo: true)
        }
        syncEngine.scheduleTodoUpload(ids: ids)
    }

    func load() {
        todos = storage.readJSON([Todo].self, from: storage.todosFile, default: [])
        save()
    }

    func save() {
        do {
            try storage.writeJSON(todos, to: storage.todosFile)
        } catch {
            // TongStorage 已记录真实错误。
        }
    }

    @discardableResult
    func add(title: String) -> Todo {
        let item = Todo(
            id: newUUID(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        todos.insert(item, at: 0)
        save()
        markChanged([item.id])
        return item
    }

    func update(_ todo: Todo) {
        replace(todo)
        save()
        markChanged([todo.id])
    }

    /// 同步引擎写回入口：不标脏。
    func upsert(_ todo: Todo) {
        replace(todo)
        save()
    }

    func updateTitle(_ id: String, title: String) {
        mutate(id) {
            $0.title = title
            $0.updatedAt = ISO8601.now()
        }
    }

    func setNotes(_ id: String, notes: String) {
        mutate(id) {
            $0.notes = notes
            $0.updatedAt = ISO8601.now()
        }
    }

    func setPlannedAt(_ id: String, date: Date?) {
        let iso = date.map { ISO8601.startOfDayString(for: $0) }
        mutate(id) {
            $0.plannedAt = iso
            $0.updatedAt = ISO8601.now()
        }
    }

    func setStatus(_ id: String, status: String) {
        mutate(id) { todo in
            let now = ISO8601.now()
            todo.status = status
            switch status {
            case TodoStatus.done:
                todo.completedAt = now
            case TodoStatus.doing:
                todo.startedAt = now
            default:
                break
            }
            todo.updatedAt = now
        }
    }

    func toggleDone(_ id: String) {
        guard let todo = todo(id: id) else { return }
        setStatus(id, status: todo.status == TodoStatus.done ? TodoStatus.todo : TodoStatus.done)
    }

    func remove(_ id: String) {
        mutate(id) {
            $0.purged = true
            $0.updatedAt = ISO8601.now()
        }
    }

    func clearCompleted() {
        let ids = todos
            .filter { $0.status == TodoStatus.done || $0.status == TodoStatus.terminated }
            .map(\.id)
        guard !ids.isEmpty else { return }
        let stamp = ISO8601.now()
        todos = todos.map { todo in
            var copy = todo
            if copy.status == TodoStatus.done || copy.status == TodoStatus.terminated {
                copy.purged = true
                copy.updatedAt = stamp
            }
            return copy
        }
        save()
        markChanged(ids)
    }

    private func compare(_ lhs: Todo, _ rhs: Todo) -> Bool {
        let leftRank = statusRank(lhs.status)
        let rightRank = statusRank(rhs.status)
        if leftRank != rightRank { return leftRank < rightRank }

        let leftOverdue = isOverdue(lhs)
        let rightOverdue = isOverdue(rhs)
        if leftOverdue != rightOverdue { return leftOverdue }

        let leftPlanned = ISO8601.date(from: lhs.plannedAt)?.timeIntervalSince1970
        let rightPlanned = ISO8601.date(from: rhs.plannedAt)?.timeIntervalSince1970
        switch (leftPlanned, rightPlanned) {
        case let (left?, right?) where left != right:
            return left < right
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        default:
            break
        }

        if lhs.status == TodoStatus.done {
            let leftDone = ISO8601.date(from: lhs.completedAt)?.timeIntervalSince1970
                ?? -Double.greatestFiniteMagnitude
            let rightDone = ISO8601.date(from: rhs.completedAt)?.timeIntervalSince1970
                ?? -Double.greatestFiniteMagnitude
            if leftDone != rightDone { return leftDone > rightDone }
        }

        let leftCreated = ISO8601.date(from: lhs.createdAt)?.timeIntervalSince1970
            ?? Double.greatestFiniteMagnitude
        let rightCreated = ISO8601.date(from: rhs.createdAt)?.timeIntervalSince1970
            ?? Double.greatestFiniteMagnitude
        return leftCreated < rightCreated
    }

    private func statusRank(_ status: String) -> Int {
        switch status {
        case TodoStatus.todo: return 0
        case TodoStatus.doing: return 1
        case TodoStatus.done: return 2
        default: return 3
        }
    }

    private func replace(_ todo: Todo) {
        if let index = todos.firstIndex(where: {
            $0.id.caseInsensitiveCompare(todo.id) == .orderedSame
        }) {
            todos[index] = todo
        } else {
            todos.append(todo)
        }
    }

    private func mutate(_ id: String, _ transform: (inout Todo) -> Void) {
        guard let index = todos.firstIndex(where: {
            $0.id.caseInsensitiveCompare(id) == .orderedSame
        }) else {
            return
        }
        transform(&todos[index])
        let changedID = todos[index].id
        save()
        markChanged([changedID])
    }
}
