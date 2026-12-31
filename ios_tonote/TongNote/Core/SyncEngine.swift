import Combine
import Foundation

struct SyncStatus: Equatable, Sendable {
    enum State: String, Sendable {
        case idle
        case syncing
        case success
        case failed
    }

    var state: State = .idle
    var lastMessage: String = ""
    var lastSyncDate: String?

    var isSyncing: Bool { state == .syncing }
}

@MainActor
final class SyncEngine: ObservableObject {
    static let shared = SyncEngine()

    @Published private(set) var status = SyncStatus()

    static let notesUploadInterval: TimeInterval = 30
    static let quickNoteUploadInterval: TimeInterval = 15

    private var pending: [SyncScope] = []
    private var isDispatching = false
    private var notesUploadTask: Task<Void, Never>?
    private var todoUploadTask: Task<Void, Never>?
    private var pendingTodoIDs: [String] = []
    private var notesUploadDeadline: Date?

    private var notes: NoteStore { .shared }
    private var todos: TodoStore { .shared }
    private var notebooks: NotebookStore { .shared }
    private var cursors: SyncCursorStore { .shared }
    private var attachments: AttachmentStore { .shared }
    private var storage: TongStorage { .shared }
    private var client: BaiduPanClient { .shared }
    private var tokenStore: BaiduPanTokenStore { .shared }

    private var notesDir: String { "\(BaiduPanConfig.remoteRoot)/notes" }
    private var todosDir: String { "\(BaiduPanConfig.remoteRoot)/todos" }
    private var notebooksPath: String { "\(BaiduPanConfig.remoteRoot)/notebooks.json" }
    private var manifestPath: String { "\(BaiduPanConfig.remoteRoot)/manifest.json" }

    private let attachmentPattern =
        "attachments/[0-9A-Fa-f-]{36}/[0-9A-Fa-f-]{36}\\.[A-Za-z0-9]+"

    private init() {}

    // MARK: - 触发

    func isLoggedIn() -> Bool {
        tokenStore.current() != nil
    }

    func scheduleNotesUpload(quick: Bool = false) {
        guard isLoggedIn() else { return }
        let wait = quick
            ? Self.quickNoteUploadInterval
            : Self.notesUploadInterval
        let deadline = Date().addingTimeInterval(wait)
        if notesUploadTask != nil, let current = notesUploadDeadline, current <= deadline {
            return
        }
        notesUploadTask?.cancel()
        notesUploadDeadline = deadline
        notesUploadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            await self.request(.dirtyNotes, priority: false)
        }
    }

    func flushNotes() async {
        notesUploadTask?.cancel()
        notesUploadTask = nil
        notesUploadDeadline = nil
        await request(.dirtyNotes, priority: false)
    }

    func flushNotesSoon(delayMilliseconds: Int = 400) {
        Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(delayMilliseconds) * 1_000_000
            )
            await self?.flushNotes()
        }
    }

    func scheduleTodoUpload(ids: [String]) {
        guard isLoggedIn(), !ids.isEmpty else { return }
        for id in ids where !pendingTodoIDs.contains(id) {
            pendingTodoIDs.append(id)
        }
        todoUploadTask?.cancel()
        todoUploadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self else { return }
            let batch = self.pendingTodoIDs
            self.pendingTodoIDs.removeAll()
            Task { [weak self] in
                for id in batch {
                    await self?.request(.oneTodo(id), priority: false)
                }
            }
        }
    }

    func syncRound() async {
        await request(.all, priority: false)
    }

    func syncSingleNote(_ noteID: String) async {
        await request(.oneNote(noteID), priority: true)
    }

    func request(_ target: SyncScope, priority: Bool = true) async {
        guard isLoggedIn() else { return }
        _ = notes.purgeExpiredTrash()
        if isDispatching {
            enqueue(target, front: priority)
            return
        }
        isDispatching = true
        defer { isDispatching = false }
        var next: SyncScope? = target
        while let current = next {
            await run(current)
            next = pending.isEmpty ? nil : pending.removeFirst()
        }
    }

    private func enqueue(_ target: SyncScope, front: Bool) {
        if pending.contains(.all) { return }
        if target == .all {
            pending.removeAll()
            pending.append(target)
            return
        }
        pending.removeAll(where: { $0 == target })
        if front {
            pending.insert(target, at: 0)
        } else {
            pending.append(target)
        }
    }

    private func hasDirtyNotes() -> Bool {
        notes.notes.contains { cursors.isDirty($0.id, isTodo: false) }
    }

    private func hasDirtyTodos() -> Bool {
        todos.todos.contains { cursors.isDirty($0.id, isTodo: true) }
    }

    private func run(_ target: SyncScope) async {
        if target == .dirtyNotes && !hasDirtyNotes() { return }
        if target == .dirtyTodos && !hasDirtyTodos() { return }
        if case .oneTodo(let id) = target, !cursors.isDirty(id, isTodo: true) { return }

        status = SyncStatus(
            state: .syncing,
            lastMessage: "",
            lastSyncDate: status.lastSyncDate
        )
        var kicked = false
        debugLog("同步开始 \(target)")
        do {
            let token = try await client.validToken()
            try await DeviceRegistry.shared.ensureNotKicked(token: token)
            var noteCount = 0
            var noteFailed = 0
            var todoCount = 0
            var todoFailed = 0
            var message = ""

            switch target {
            case .all:
                await migrateNotesIfNeeded(token: token)
                (noteCount, noteFailed) = try await syncNotes(token: token)
                do {
                    try await syncNotebooks(token: token)
                } catch {
                    debugLog("笔记本同步失败：\(error.localizedDescription)")
                }
                (todoCount, todoFailed) = try await syncTodos(token: token)
                message = "笔记 \(noteCount) 篇 · 任务 \(todoCount) 条"
            case .notes:
                await migrateNotesIfNeeded(token: token)
                (noteCount, noteFailed) = try await syncNotes(token: token)
                do {
                    try await syncNotebooks(token: token)
                } catch {
                    debugLog("笔记本同步失败：\(error.localizedDescription)")
                }
                message = "已同步笔记 \(noteCount) 篇"
            case .oneNote(let id):
                (noteCount, noteFailed) = try await syncNotes(token: token, onlyNoteID: id)
                message = "已同步本篇"
            case .dirtyNotes:
                (noteCount, noteFailed) = try await syncNotes(token: token, dirtyOnly: true)
                message = "已上传笔记"
            case .todos:
                (todoCount, todoFailed) = try await syncTodos(token: token)
                message = "已同步任务"
            case .dirtyTodos:
                (todoCount, todoFailed) = try await syncTodos(token: token, dirtyOnly: true)
                message = "已上传任务"
            case .oneTodo(let id):
                (todoCount, todoFailed) = try await syncTodos(token: token, onlyTodoID: id)
                message = "已上传任务"
            }

            let failed = noteFailed + todoFailed
            status = SyncStatus(
                state: failed > 0 ? .failed : .success,
                lastMessage: failed > 0
                    ? "\(failed) 篇未同步，下一轮自动重试"
                    : message,
                lastSyncDate: ISO8601.now()
            )
            debugLog(
                failed > 0
                    ? "同步部分失败 \(target) 笔记失败 \(noteFailed) · 任务失败 \(todoFailed)"
                    : "同步成功 \(target)"
            )
        } catch let error as DeviceKickedError {
            kicked = true
            status = SyncStatus(
                state: .failed,
                lastMessage: error.localizedDescription,
                lastSyncDate: status.lastSyncDate
            )
            debugLog("同步失败（被下线）：\(error.localizedDescription)")
        } catch {
            status = SyncStatus(
                state: .failed,
                lastMessage: error.localizedDescription,
                lastSyncDate: status.lastSyncDate
            )
            debugLog("同步失败：\(error.localizedDescription)")
        }
        if kicked {
            pending.removeAll()
            AuthState.shared.signOutFromKick()
        }
    }

    /// 强制用云端本篇覆盖本地；仅在三方合并入口之外由用户手动触发。
    func pullSingleNote(_ noteID: String) async -> Note? {
        if status.isSyncing || isDispatching { return nil }
        status = SyncStatus(
            state: .syncing,
            lastMessage: "",
            lastSyncDate: status.lastSyncDate
        )
        do {
            let token = try await client.validToken()
            let remoteMtimes = try await client.listJsonFiles(dir: notesDir, token: token)
            guard let cloudKey = remoteMtimes.keys.first(where: {
                $0.caseInsensitiveCompare(noteID) == .orderedSame
            }) else {
                status = SyncStatus(
                    state: .failed,
                    lastMessage: "云端暂无本篇",
                    lastSyncDate: status.lastSyncDate
                )
                debugLog("同步本篇：云端列表里没有 \(noteID)")
                return nil
            }
            let data = try await client.downloadData(
                path: "\(notesDir)/\(cloudKey).json",
                token: token
            )
            let remote = try AppJSON.decode(Note.self, from: data)
            await applyRemoteNote(
                remote,
                remoteRev: remote.rev,
                serverMtime: remoteMtimes[cloudKey],
                token: token
            )
            status = SyncStatus(
                state: .success,
                lastMessage: "已从云端更新本篇",
                lastSyncDate: ISO8601.now()
            )
            debugLog("同步本篇成功：\(remote.title) rev=\(remote.rev)")
            return remote
        } catch {
            status = SyncStatus(
                state: .failed,
                lastMessage: error.localizedDescription,
                lastSyncDate: status.lastSyncDate
            )
            debugLog("同步本篇失败：\(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - 笔记同步

    private func syncNotes(
        token: String,
        onlyNoteID: String? = nil,
        dirtyOnly: Bool = false
    ) async throws -> (Int, Int) {
        let remoteMtimes = try await client.listJsonFiles(dir: notesDir, token: token)
        var ids: [String] = []
        var seen: Set<String> = []
        for raw in notes.notes.map(\.id) + Array(remoteMtimes.keys) {
            let key = raw.uppercased()
            if seen.insert(key).inserted {
                ids.append(raw)
            }
        }
        if let onlyNoteID {
            ids = ids.filter { $0.caseInsensitiveCompare(onlyNoteID) == .orderedSame }
        }
        if dirtyOnly {
            ids = ids.filter {
                notes.note(id: $0) != nil && cursors.isDirty($0, isTodo: false)
            }
        }

        var done = 0
        var failed = 0
        for id in ids {
            do {
                try await syncOneNote(
                    id: id,
                    serverMtime: remoteMtimes[id.uppercased()],
                    token: token
                )
                done += 1
            } catch {
                failed += 1
                debugLog("笔记同步失败 \(id)：\(error.localizedDescription)")
            }
        }
        return (done, failed)
    }

    private func syncOneNote(id: String, serverMtime: Int64?, token: String) async throws {
        let cursor = cursors.cursor(id, isTodo: false)
        if SyncRules.shouldSkipFetch(serverMtime: serverMtime, cursor: cursor) {
            return
        }

        let remoteNote: Note?
        if serverMtime == nil {
            if let cursor, cursor.baseRev != 0 {
                debugLog("云端列表暂缺 \(id)（本篇曾同步），跳过本轮避免误覆盖")
                return
            }
            remoteNote = nil
        } else {
            let data = try await client.downloadData(
                path: "\(notesDir)/\(id.uppercased()).json",
                token: token
            )
            remoteNote = try AppJSON.decode(Note.self, from: data)
        }

        let local = notes.note(id: id)
        let remoteRev = remoteNote?.rev
        let dirty = cursor?.dirty == true
        let step = SyncRules.afterFetch(
            dirty: dirty,
            remoteRev: remoteRev,
            remoteUpdatedAt: remoteNote?.updatedAt,
            localUpdatedAt: local?.updatedAt,
            cursor: cursor
        )
        switch step {
        case .skip:
            return
        case .rememberMtime:
            if let serverMtime {
                var next = cursor ?? SyncCursor()
                next.serverMtime = serverMtime
                cursors.set(next, id: id, isTodo: false)
            }
        case .useRemote:
            if let remoteNote {
                await applyRemoteNote(
                    remoteNote,
                    remoteRev: remoteRev ?? 0,
                    serverMtime: serverMtime,
                    token: token
                )
            }
        case .upload(let rev):
            guard let local else { return }
            if let published = try await publish(note: local, baseRev: rev, token: token) {
                applyLocalPublished(published, serverMtime: serverMtime)
            }
        case .conflict:
            if let local, let remoteNote {
                try await resolveConflict(
                    local: local,
                    remote: remoteNote,
                    remoteRev: remoteRev ?? 0,
                    serverMtime: serverMtime,
                    token: token
                )
            } else if let remoteNote {
                await applyRemoteNote(
                    remoteNote,
                    remoteRev: remoteRev ?? 0,
                    serverMtime: serverMtime,
                    token: token
                )
            }
        }
    }

    private func publish(note: Note, baseRev: Int64, token: String) async throws -> Note? {
        var rev = baseRev
        var attempt = 0
        while attempt < 3 {
            var toPublish = note
            toPublish.rev = rev
            try await uploadNote(toPublish, token: token)

            var confirmed: Note?
            for retry in 0..<3 {
                if retry > 0 {
                    try? await Task.sleep(
                        nanoseconds: UInt64(400 * retry) * 1_000_000
                    )
                }
                if let data = try? await client.downloadData(
                    path: "\(notesDir)/\(note.id.uppercased()).json",
                    token: token
                ),
                   let decoded = try? AppJSON.decode(Note.self, from: data) {
                    confirmed = decoded
                    break
                }
            }

            guard let confirmed else {
                debugLog("上传已成功但回读未确认 \(note.id)，留待下轮校验")
                return toPublish
            }
            if confirmed.rev == rev && SyncRules.sameTime(confirmed.updatedAt, toPublish.updatedAt) {
                return toPublish
            }

            let step = SyncRules.afterFetch(
                dirty: true,
                remoteRev: confirmed.rev,
                remoteUpdatedAt: confirmed.updatedAt,
                localUpdatedAt: toPublish.updatedAt,
                cursor: SyncCursor(baseRev: rev, baseUpdatedAt: toPublish.updatedAt)
            )
            if case .upload(let nextRev) = step {
                rev = nextRev
            } else {
                return nil
            }
            attempt += 1
        }
        throw BaiduPanError(message: "笔记「\(note.title)」连续三次没能写上云端")
    }

    private func uploadNote(_ note: Note, token: String) async throws {
        try await uploadAttachmentsFor(
            body: note.body,
            ownerID: note.id,
            token: token,
            isTodo: false
        )
        let data = try AppJSON.encode(note)
        try await client.uploadData(
            data,
            path: "\(notesDir)/\(note.id.uppercased()).json",
            token: token
        )
    }

    private func applyLocalPublished(_ note: Note, serverMtime: Int64?) {
        notes.upsert(note)
        let cursor = SyncCursor(
            baseRev: note.rev,
            baseUpdatedAt: note.updatedAt,
            serverMtime: serverMtime,
            dirty: false,
            uploadedAttachments: attachmentPaths(note.body)
        )
        cursors.set(cursor, id: note.id, isTodo: false)
    }

    private func applyRemoteNote(
        _ remote: Note,
        remoteRev: Int64,
        serverMtime: Int64?,
        token: String
    ) async {
        await downloadAttachmentsFor(
            body: remote.body,
            ownerID: remote.id,
            token: token
        )
        notes.upsert(remote)
        let cursor = SyncCursor(
            baseRev: remoteRev,
            baseUpdatedAt: remote.updatedAt,
            serverMtime: serverMtime,
            dirty: false,
            uploadedAttachments: attachmentPaths(remote.body)
        )
        cursors.set(cursor, id: remote.id, isTodo: false)
        if remote.purged {
            attachments.removeAttachmentsIfUnreferenced(noteId: remote.id)
        }
    }

    private func applyRemoteTodo(
        _ remote: Todo,
        serverMtime: Int64?,
        token: String
    ) async {
        await downloadAttachmentsFor(
            body: remote.notes,
            ownerID: remote.id,
            token: token
        )
        todos.upsert(remote)
        let cursor = SyncCursor(
            baseRev: remote.rev,
            baseUpdatedAt: remote.updatedAt,
            serverMtime: serverMtime,
            dirty: false,
            uploadedAttachments: attachmentPaths(remote.notes),
            baseTodo: remote
        )
        cursors.set(cursor, id: remote.id, isTodo: true)
    }

    private func resolveConflict(
        local: Note,
        remote: Note,
        remoteRev: Int64,
        serverMtime: Int64?,
        token: String
    ) async throws {
        if SyncRules.remoteWins(
            localUpdatedAt: local.updatedAt,
            remoteUpdatedAt: remote.updatedAt
        ) {
            let copy = conflictCopy(local)
            notes.upsert(copy)
            if let published = try await publish(note: copy, baseRev: 1, token: token) {
                notes.upsert(published)
                let next = SyncCursor(
                    baseRev: published.rev,
                    baseUpdatedAt: published.updatedAt,
                    serverMtime: nil,
                    dirty: false,
                    uploadedAttachments: attachmentPaths(published.body)
                )
                cursors.set(next, id: published.id, isTodo: false)
            }
            await applyRemoteNote(
                remote,
                remoteRev: remoteRev,
                serverMtime: serverMtime,
                token: token
            )
        } else {
            let cloudCopy = conflictCopy(remote)
            _ = try await publish(note: cloudCopy, baseRev: 1, token: token)
            let winnerRev = max(local.rev, remoteRev) + 1
            if let published = try await publish(note: local, baseRev: winnerRev, token: token) {
                applyLocalPublished(published, serverMtime: serverMtime)
            }
        }
    }

    private func conflictCopy(_ note: Note) -> Note {
        var copy = note
        if !copy.title.hasSuffix("（冲突副本）") {
            copy.title += "（冲突副本）"
        }
        copy.id = newUUID()
        copy.rev = 0
        copy.purged = false
        return copy
    }

    // MARK: - 任务同步

    private func syncTodos(
        token: String,
        dirtyOnly: Bool = false,
        onlyTodoID: String? = nil
    ) async throws -> (Int, Int) {
        let remoteMtimes = try await client.listJsonFiles(dir: todosDir, token: token)
        var ids: [String] = []
        var seen: Set<String> = []
        for raw in todos.todos.map(\.id) + Array(remoteMtimes.keys) {
            let key = raw.uppercased()
            if seen.insert(key).inserted {
                ids.append(raw)
            }
        }
        if dirtyOnly {
            ids = ids.filter {
                todos.todo(id: $0) != nil && cursors.isDirty($0, isTodo: true)
            }
        }
        if let onlyTodoID {
            ids = ids.filter { $0.caseInsensitiveCompare(onlyTodoID) == .orderedSame }
        }

        var done = 0
        var failed = 0
        for id in ids {
            do {
                try await syncOneTodo(
                    id: id,
                    serverMtime: remoteMtimes[id.uppercased()],
                    token: token
                )
                done += 1
            } catch {
                failed += 1
                debugLog("任务同步失败 \(id)：\(error.localizedDescription)")
            }
        }
        return (done, failed)
    }

    private func syncOneTodo(id: String, serverMtime: Int64?, token: String) async throws {
        let cursor = cursors.cursor(id, isTodo: true)
        if let localTodo = todos.todo(id: id), !localTodo.notes.isEmpty {
            await downloadAttachmentsFor(
                body: localTodo.notes,
                ownerID: id,
                token: token
            )
        }
        if SyncRules.shouldSkipFetch(serverMtime: serverMtime, cursor: cursor) {
            return
        }

        let remoteTodo: Todo?
        if serverMtime == nil {
            if let cursor, cursor.baseRev != 0 {
                debugLog("云端列表暂缺任务 \(id)（曾同步），跳过本轮避免误覆盖")
                return
            }
            remoteTodo = nil
        } else {
            let data = try await client.downloadData(
                path: "\(todosDir)/\(id.uppercased()).json",
                token: token
            )
            remoteTodo = try AppJSON.decode(Todo.self, from: data)
        }

        let local = todos.todo(id: id)
        let dirty = cursor?.dirty == true
        let step = SyncRules.afterFetch(
            dirty: dirty,
            remoteRev: remoteTodo?.rev,
            remoteUpdatedAt: remoteTodo?.updatedAt,
            localUpdatedAt: local?.updatedAt,
            cursor: cursor
        )
        switch step {
        case .skip:
            return
        case .rememberMtime:
            if let serverMtime {
                var next = cursor ?? SyncCursor()
                next.serverMtime = serverMtime
                next.baseTodo = local ?? cursor?.baseTodo
                cursors.set(next, id: id, isTodo: true)
            }
        case .useRemote:
            if let remoteTodo {
                await applyRemoteTodo(remoteTodo, serverMtime: serverMtime, token: token)
            }
        case .upload(let rev):
            guard let local else { return }
            if let published = try await publishTodo(local, baseRev: rev, token: token) {
                todos.upsert(published)
                let next = SyncCursor(
                    baseRev: published.rev,
                    baseUpdatedAt: published.updatedAt,
                    serverMtime: serverMtime,
                    dirty: false,
                    uploadedAttachments: attachmentPaths(published.notes),
                    baseTodo: published
                )
                cursors.set(next, id: id, isTodo: true)
            }
        case .conflict:
            guard let local, let remoteTodo else {
                if let remoteTodo {
                    await applyRemoteTodo(remoteTodo, serverMtime: serverMtime, token: token)
                }
                return
            }
            switch SyncRules.mergeTodos(base: cursor?.baseTodo, local: local, remote: remoteTodo) {
            case .merged(let merged):
                await downloadAttachmentsFor(
                    body: merged.notes,
                    ownerID: merged.id,
                    token: token
                )
                let winnerRev = max(local.rev, remoteTodo.rev) + 1
                if let published = try await publishTodo(merged, baseRev: winnerRev, token: token) {
                    todos.upsert(published)
                    let next = SyncCursor(
                        baseRev: published.rev,
                        baseUpdatedAt: published.updatedAt,
                        serverMtime: nil,
                        dirty: false,
                        uploadedAttachments: attachmentPaths(published.notes),
                        baseTodo: published
                    )
                    cursors.set(next, id: id, isTodo: true)
                }
            case .unresolved:
                if SyncRules.remoteWins(
                    localUpdatedAt: local.updatedAt,
                    remoteUpdatedAt: remoteTodo.updatedAt
                ) {
                    await applyRemoteTodo(remoteTodo, serverMtime: serverMtime, token: token)
                } else {
                    let winnerRev = max(local.rev, remoteTodo.rev) + 1
                    if let published = try await publishTodo(local, baseRev: winnerRev, token: token) {
                        todos.upsert(published)
                        let next = SyncCursor(
                            baseRev: published.rev,
                            baseUpdatedAt: published.updatedAt,
                            serverMtime: nil,
                            dirty: false,
                            uploadedAttachments: attachmentPaths(published.notes),
                            baseTodo: published
                        )
                        cursors.set(next, id: id, isTodo: true)
                    }
                }
            }
        }
    }

    private func publishTodo(_ todo: Todo, baseRev: Int64, token: String) async throws -> Todo? {
        var rev = baseRev
        var attempt = 0
        while attempt < 3 {
            var toPublish = todo
            toPublish.rev = rev
            if !todo.purged {
                try await uploadAttachmentsFor(
                    body: todo.notes,
                    ownerID: todo.id,
                    token: token,
                    isTodo: true
                )
            }
            let data = try AppJSON.encode(toPublish)
            try await client.uploadData(
                data,
                path: "\(todosDir)/\(todo.id.uppercased()).json",
                token: token
            )

            var confirmed: Todo?
            for retry in 0..<3 {
                if retry > 0 {
                    try? await Task.sleep(
                        nanoseconds: UInt64(400 * retry) * 1_000_000
                    )
                }
                if let bytes = try? await client.downloadData(
                    path: "\(todosDir)/\(todo.id.uppercased()).json",
                    token: token
                ),
                   let decoded = try? AppJSON.decode(Todo.self, from: bytes) {
                    confirmed = decoded
                    break
                }
            }
            guard let confirmed else {
                debugLog("任务上传已成功但回读未确认 \(todo.id)，留待下轮校验")
                return toPublish
            }
            if confirmed.rev == rev && SyncRules.sameTime(confirmed.updatedAt, toPublish.updatedAt) {
                return toPublish
            }
            let step = SyncRules.afterFetch(
                dirty: true,
                remoteRev: confirmed.rev,
                remoteUpdatedAt: confirmed.updatedAt,
                localUpdatedAt: toPublish.updatedAt,
                cursor: SyncCursor(baseRev: rev, baseUpdatedAt: toPublish.updatedAt)
            )
            if case .upload(let nextRev) = step {
                rev = nextRev
            } else {
                return nil
            }
            attempt += 1
        }
        throw BaiduPanError(message: "任务「\(todo.title)」连续三次没能写上云端")
    }

    // MARK: - 笔记本同步

    private struct NotebooksPayload: Codable {
        var names: [String] = []
        var removed: [String] = []

        enum CodingKeys: String, CodingKey {
            case names, removed
        }

        init(names: [String] = [], removed: [String] = []) {
            self.names = names
            self.removed = removed
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            names = try c.decodeIfPresent([String].self, forKey: .names) ?? []
            removed = try c.decodeIfPresent([String].self, forKey: .removed) ?? []
        }
    }

    private func syncNotebooks(token: String) async throws {
        let rootFiles = try await client.listJsonFiles(
            dir: BaiduPanConfig.remoteRoot,
            token: token
        )
        let remote: NotebooksPayload
        if rootFiles["NOTEBOOKS"] != nil {
            let data = try await client.downloadData(path: notebooksPath, token: token)
            remote = try AppJSON.decode(NotebooksPayload.self, from: data)
        } else {
            remote = NotebooksPayload()
        }

        let localNames = notebooks.customNotebooks
        let localRemoved = notebooks.removedNotebooks
        let removed = Array(Set(localRemoved + remote.removed)).sorted()
        let names = Array(
            Set(localNames + remote.names)
                .subtracting(Set(removed))
                .filter { $0 != Notebooks.all && !Notebooks.isBuiltIn($0) }
        ).sorted()
        let changed = names != remote.names || removed != remote.removed
        if changed {
            let payload = NotebooksPayload(names: names, removed: removed)
            let data = try AppJSON.encode(payload)
            try await client.uploadData(data, path: notebooksPath, token: token)
        }
        notebooks.applyCloud(names: names, removed: removed)
    }

    // MARK: - 附件

    private func attachmentPaths(_ body: String) -> [String] {
        RegexTool.matches(attachmentPattern, in: body).compactMap { $0.groups.first }
    }

    private func uploadAttachmentsFor(
        body: String,
        ownerID: String,
        token: String,
        isTodo: Bool
    ) async throws {
        let uploaded = cursors.cursor(ownerID, isTodo: isTodo)?.uploadedAttachments ?? []
        for relativePath in attachmentPaths(body) where !uploaded.contains(relativePath) {
            let fileURL = attachments.absoluteURL(for: relativePath)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            let data = try Data(contentsOf: fileURL)
            try await client.uploadData(
                data,
                path: "\(BaiduPanConfig.remoteRoot)/\(relativePath)",
                token: token
            )
        }
    }

    private func downloadAttachmentsFor(
        body: String,
        ownerID: String,
        token: String
    ) async {
        for relativePath in attachmentPaths(body) {
            let fileURL = attachments.absoluteURL(for: relativePath)
            if FileManager.default.fileExists(atPath: fileURL.path) { continue }
            do {
                let data = try await client.downloadData(
                    path: "\(BaiduPanConfig.remoteRoot)/\(relativePath)",
                    token: token
                )
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: fileURL, options: .atomic)
                debugLog("附件下载成功 \(relativePath) (\(data.count)B)")
            } catch {
                debugLog("附件下载失败 \(relativePath)：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 旧格式迁移

    private struct LegacyManifest: Codable {
        var notes: [Note] = []

        enum CodingKeys: String, CodingKey {
            case notes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            notes = try c.decodeIfPresent([Note].self, forKey: .notes) ?? []
        }
    }

    private func migrateNotesIfNeeded(token: String) async {
        do {
            let rootFiles = try await client.listJsonFiles(
                dir: BaiduPanConfig.remoteRoot,
                token: token
            )
            if rootFiles["MANIFEST"] == nil { return }
            let existing = try await client.listJsonFiles(dir: notesDir, token: token)
            if !existing.isEmpty { return }
            let data = try await client.downloadData(path: manifestPath, token: token)
            let manifest = try AppJSON.decode(LegacyManifest.self, from: data)
            for note in manifest.notes {
                let json = try AppJSON.encode(note)
                try await client.uploadData(
                    json,
                    path: "\(notesDir)/\(note.id.uppercased()).json",
                    token: token
                )
            }
        } catch {
            debugLog("旧 manifest 迁移跳过：\(error.localizedDescription)")
        }
    }

    private func debugLog(_ message: String) {
        let line = "\(ISO8601.now()) \(message)\n"
        let data = Data(line.utf8)
        let url = storage.syncLogFile
        do {
            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: url, options: .atomic)
            }
        } catch {
            // 诊断日志失败不应影响同步主链路。
        }
    }
}
