import Foundation

enum SyncStep: Equatable, Sendable {
    case skip
    case rememberMtime
    case useRemote
    case upload(Int64)
    case conflict
}

enum TodoMergeResult: Equatable, Sendable {
    case merged(Todo)
    case unresolved
}

enum SyncRules {
    static let toleranceSeconds: Int64 = 1

    static func sameTime(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b,
              let first = ISO8601.date(from: a),
              let second = ISO8601.date(from: b) else {
            return false
        }
        let aSeconds = Int64(first.timeIntervalSince1970.rounded(.towardZero))
        let bSeconds = Int64(second.timeIntervalSince1970.rounded(.towardZero))
        return abs(aSeconds - bSeconds) <= toleranceSeconds
    }

    static func shouldSkipFetch(serverMtime: Int64?, cursor: SyncCursor?) -> Bool {
        guard let cursor, !cursor.dirty,
              let serverMtime, let cached = cursor.serverMtime else {
            return false
        }
        return serverMtime == cached
    }

    static func remoteWins(localUpdatedAt: String?, remoteUpdatedAt: String?) -> Bool {
        guard let remoteUpdatedAt else { return false }
        guard let localUpdatedAt else { return true }
        guard let remote = ISO8601.date(from: remoteUpdatedAt),
              let local = ISO8601.date(from: localUpdatedAt) else {
            return true
        }
        return !remote.isBefore(local)
    }

    static func afterFetch(
        dirty: Bool,
        remoteRev: Int64?,
        remoteUpdatedAt: String?,
        localUpdatedAt: String?,
        cursor: SyncCursor?
    ) -> SyncStep {
        guard let remoteRev else {
            let baseRev = cursor?.baseRev ?? 0
            var rev: Int64 = baseRev == 0 ? 1 : baseRev + (dirty ? 1 : 0)
            if rev < 1 { rev = 1 }
            return .upload(rev)
        }

        let baseRev = cursor?.baseRev
        let baseUpdatedAt = cursor?.baseUpdatedAt
        let neverSynced = (baseRev == nil || baseRev == 0) && baseUpdatedAt == nil
        if neverSynced {
            if !dirty { return .useRemote }
            return sameTime(remoteUpdatedAt, localUpdatedAt) ? .useRemote : .conflict
        }

        let changed = remoteRev != baseRev
            || baseUpdatedAt == nil
            || !sameTime(remoteUpdatedAt, baseUpdatedAt)
        if !dirty {
            return changed ? .useRemote : .rememberMtime
        }
        if !changed {
            let rev = (baseRev ?? 0) + 1
            return .upload(max(rev, 1))
        }
        return .conflict
    }

    static func mergeTodos(base: Todo?, local: Todo, remote: Todo) -> TodoMergeResult {
        guard let base, local.id.caseInsensitiveCompare(remote.id) == .orderedSame else {
            return .unresolved
        }
        if local.notes != base.notes && remote.notes != base.notes && local.notes != remote.notes {
            return .unresolved
        }

        let remoteNewer = remoteWins(
            localUpdatedAt: local.updatedAt,
            remoteUpdatedAt: remote.updatedAt
        )
        var merged = base
        merged.id = local.id
        merged.createdAt = base.createdAt
        merged.title = threeWay(local.title, remote.title, base.title) {
            remoteNewer ? remote.title : local.title
        }
        merged.notes = threeWay(local.notes, remote.notes, base.notes) {
            local.notes
        }
        merged.status = threeWay(local.status, remote.status, base.status) {
            mergeStatus(local.status, remote.status)
        }
        merged.plannedAt = threeWay(local.plannedAt, remote.plannedAt, base.plannedAt) {
            pickDate(local.plannedAt, remote.plannedAt, localNewer: !remoteNewer)
        }
        merged.startedAt = threeWay(local.startedAt, remote.startedAt, base.startedAt) {
            pickDate(local.startedAt, remote.startedAt, localNewer: !remoteNewer)
        }
        merged.completedAt = threeWay(local.completedAt, remote.completedAt, base.completedAt) {
            pickDate(local.completedAt, remote.completedAt, localNewer: !remoteNewer)
        }
        merged.order = threeWay(local.order, remote.order, base.order) {
            remoteNewer ? remote.order : local.order
        }
        merged.purged = local.purged || remote.purged
        merged.rev = max(local.rev, remote.rev)
        merged.updatedAt = laterOf(local.updatedAt, remote.updatedAt)
        return .merged(merged)
    }

    private static func threeWay<T: Equatable>(
        _ local: T,
        _ remote: T,
        _ base: T,
        bothChanged: () -> T
    ) -> T {
        if local == remote { return local }
        if local == base { return remote }
        if remote == base { return local }
        return bothChanged()
    }

    private static func mergeStatus(_ local: String, _ remote: String) -> String {
        if local == TodoStatus.terminated || remote == TodoStatus.terminated {
            return TodoStatus.terminated
        }
        func rank(_ status: String) -> Int {
            switch status {
            case TodoStatus.doing: return 1
            case TodoStatus.done: return 2
            default: return 0
            }
        }
        return rank(local) >= rank(remote) ? local : remote
    }

    private static func pickDate(
        _ local: String?,
        _ remote: String?,
        localNewer: Bool
    ) -> String? {
        if local == nil { return remote }
        if remote == nil { return local }
        return localNewer ? local : remote
    }

    private static func laterOf(_ a: String, _ b: String) -> String {
        guard let first = ISO8601.date(from: a),
              let second = ISO8601.date(from: b) else {
            return max(a, b)
        }
        return first.isBefore(second) ? b : a
    }
}

private extension Date {
    func isBefore(_ other: Date) -> Bool {
        self < other
    }
}
