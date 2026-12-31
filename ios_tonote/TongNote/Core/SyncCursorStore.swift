import Combine
import Foundation

@MainActor
final class SyncCursorStore: ObservableObject {
    static let shared = SyncCursorStore()

    @Published private(set) var dirtyCount: Int = 0

    private var noteCursors: [String: SyncCursor] = [:]
    private var todoCursors: [String: SyncCursor] = [:]
    private let storage = TongStorage.shared

    private init() {}

    func load() {
        noteCursors = storage.readJSON(
            [String: SyncCursor].self,
            from: storage.noteSyncFile,
            default: [:]
        )
        todoCursors = storage.readJSON(
            [String: SyncCursor].self,
            from: storage.todoSyncFile,
            default: [:]
        )
        recount()
    }

    func save() {
        do {
            try storage.writeJSON(noteCursors, to: storage.noteSyncFile)
            try storage.writeJSON(todoCursors, to: storage.todoSyncFile)
        } catch {
            // TongStorage 已记录真实错误。
        }
    }

    func cursor(_ id: String, isTodo: Bool) -> SyncCursor? {
        let map = isTodo ? todoCursors : noteCursors
        guard let key = matchingKey(id, in: map) else { return nil }
        return map[key]
    }

    func isDirty(_ id: String, isTodo: Bool) -> Bool {
        cursor(id, isTodo: isTodo)?.dirty == true
    }

    func markDirty(_ id: String, isTodo: Bool) {
        if isTodo {
            let key = matchingKey(id, in: todoCursors) ?? id
            var current = todoCursors[key] ?? SyncCursor()
            current.dirty = true
            todoCursors[key] = current
        } else {
            let key = matchingKey(id, in: noteCursors) ?? id
            var current = noteCursors[key] ?? SyncCursor()
            current.dirty = true
            noteCursors[key] = current
        }
        save()
        recount()
    }

    func set(_ cursor: SyncCursor, id: String, isTodo: Bool) {
        if isTodo {
            let key = matchingKey(id, in: todoCursors) ?? id
            todoCursors[key] = cursor
        } else {
            let key = matchingKey(id, in: noteCursors) ?? id
            noteCursors[key] = cursor
        }
        save()
        recount()
    }

    func clear(_ id: String, isTodo: Bool) {
        if isTodo {
            if let key = matchingKey(id, in: todoCursors) {
                todoCursors.removeValue(forKey: key)
            }
        } else {
            if let key = matchingKey(id, in: noteCursors) {
                noteCursors.removeValue(forKey: key)
            }
        }
        save()
        recount()
    }

    private func matchingKey(_ id: String, in map: [String: SyncCursor]) -> String? {
        if map[id] != nil { return id }
        return map.keys.first(where: { $0.caseInsensitiveCompare(id) == .orderedSame })
    }

    private func recount() {
        dirtyCount = noteCursors.values.filter(\.dirty).count
            + todoCursors.values.filter(\.dirty).count
    }
}
