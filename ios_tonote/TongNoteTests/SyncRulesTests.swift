import XCTest
@testable import TongNote

final class SyncRulesTests: XCTestCase {
    private let t0 = "2026-11-12T09:55:00Z"
    private let t1 = "2026-11-12T10:00:00Z"
    private let t1Plus1 = "2026-11-12T10:00:01Z"
    private let t1Plus2 = "2026-11-12T10:00:02Z"
    private let t2 = "2026-11-12T10:05:00Z"

    func testSameTimeExactAndTolerance() {
        XCTAssertTrue(SyncRules.sameTime(t1, t1))
        XCTAssertTrue(SyncRules.sameTime(t1, t1Plus1))
        XCTAssertTrue(SyncRules.sameTime(t1Plus1, t1))
        XCTAssertFalse(SyncRules.sameTime(t1, t1Plus2))
        XCTAssertFalse(SyncRules.sameTime(t1, t2))
    }

    func testSameTimeTimezoneAndInvalidValues() {
        XCTAssertTrue(
            SyncRules.sameTime(
                "2026-11-12T10:00:00Z",
                "2026-11-12T18:00:00+08:00"
            )
        )
        XCTAssertFalse(SyncRules.sameTime(nil, t1))
        XCTAssertFalse(SyncRules.sameTime(t1, nil))
        XCTAssertFalse(SyncRules.sameTime(nil, nil))
        XCTAssertFalse(SyncRules.sameTime("2026-11-12 10:00:00", t1))
        XCTAssertFalse(SyncRules.sameTime("", t1))
    }

    func testRemoteWins() {
        XCTAssertFalse(SyncRules.remoteWins(localUpdatedAt: t1, remoteUpdatedAt: nil))
        XCTAssertTrue(SyncRules.remoteWins(localUpdatedAt: nil, remoteUpdatedAt: t1))
        XCTAssertTrue(SyncRules.remoteWins(localUpdatedAt: t0, remoteUpdatedAt: t1))
        XCTAssertFalse(SyncRules.remoteWins(localUpdatedAt: t2, remoteUpdatedAt: t1))
        XCTAssertTrue(SyncRules.remoteWins(localUpdatedAt: t1, remoteUpdatedAt: t1))
        XCTAssertTrue(
            SyncRules.remoteWins(
                localUpdatedAt: t1,
                remoteUpdatedAt: "not-a-date"
            )
        )
    }

    func testShouldSkipFetch() {
        XCTAssertFalse(SyncRules.shouldSkipFetch(serverMtime: 1000, cursor: nil))
        let dirty = SyncCursor(serverMtime: 1000, dirty: true)
        XCTAssertFalse(SyncRules.shouldSkipFetch(serverMtime: 1000, cursor: dirty))
        let clean = SyncCursor(serverMtime: 1000, dirty: false)
        XCTAssertTrue(SyncRules.shouldSkipFetch(serverMtime: 1000, cursor: clean))
        XCTAssertFalse(SyncRules.shouldSkipFetch(serverMtime: 2000, cursor: clean))
        let noMtime = SyncCursor(serverMtime: nil, dirty: false)
        XCTAssertFalse(SyncRules.shouldSkipFetch(serverMtime: 1000, cursor: noMtime))
        XCTAssertFalse(SyncRules.shouldSkipFetch(serverMtime: nil, cursor: clean))
    }

    func testAfterFetchRemoteMissing() {
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: true,
                remoteRev: nil,
                remoteUpdatedAt: nil,
                localUpdatedAt: t1,
                cursor: nil
            ),
            .upload(1)
        )
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: false,
                remoteRev: nil,
                remoteUpdatedAt: nil,
                localUpdatedAt: t1,
                cursor: nil
            ),
            .upload(1)
        )
        let cursor = SyncCursor(baseRev: 5, baseUpdatedAt: t1)
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: false,
                remoteRev: nil,
                remoteUpdatedAt: nil,
                localUpdatedAt: t1,
                cursor: cursor
            ),
            .upload(5)
        )
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: true,
                remoteRev: nil,
                remoteUpdatedAt: nil,
                localUpdatedAt: t2,
                cursor: cursor
            ),
            .upload(6)
        )
    }

    func testAfterFetchNeverSyncedWithRemoteFile() {
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: false,
                remoteRev: 3,
                remoteUpdatedAt: t1,
                localUpdatedAt: t0,
                cursor: nil
            ),
            .useRemote
        )
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: true,
                remoteRev: 3,
                remoteUpdatedAt: t1,
                localUpdatedAt: t1,
                cursor: SyncCursor()
            ),
            .useRemote
        )
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: true,
                remoteRev: 3,
                remoteUpdatedAt: t2,
                localUpdatedAt: t0,
                cursor: SyncCursor()
            ),
            .conflict
        )
    }

    func testAfterFetchWithBaseline() {
        let cursor = SyncCursor(baseRev: 2, baseUpdatedAt: t1)
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: false,
                remoteRev: 2,
                remoteUpdatedAt: t1Plus1,
                localUpdatedAt: t1,
                cursor: cursor
            ),
            .rememberMtime
        )
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: false,
                remoteRev: 3,
                remoteUpdatedAt: t2,
                localUpdatedAt: t1,
                cursor: cursor
            ),
            .useRemote
        )
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: false,
                remoteRev: 2,
                remoteUpdatedAt: t2,
                localUpdatedAt: t1,
                cursor: cursor
            ),
            .useRemote
        )
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: true,
                remoteRev: 2,
                remoteUpdatedAt: t1,
                localUpdatedAt: t2,
                cursor: cursor
            ),
            .upload(3)
        )
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: true,
                remoteRev: 3,
                remoteUpdatedAt: t2,
                localUpdatedAt: t2,
                cursor: cursor
            ),
            .conflict
        )
    }

    func testAfterFetchMissingBaseUpdatedAtIsConservative() {
        let cursor = SyncCursor(baseRev: 2, baseUpdatedAt: nil)
        XCTAssertEqual(
            SyncRules.afterFetch(
                dirty: false,
                remoteRev: 2,
                remoteUpdatedAt: t1,
                localUpdatedAt: t2,
                cursor: cursor
            ),
            .useRemote
        )
    }

    func testEndToEndUploadThenRememberMtime() {
        let first = SyncRules.afterFetch(
            dirty: true,
            remoteRev: nil,
            remoteUpdatedAt: nil,
            localUpdatedAt: t1,
            cursor: nil
        )
        XCTAssertEqual(first, .upload(1))
        let second = SyncRules.afterFetch(
            dirty: false,
            remoteRev: 1,
            remoteUpdatedAt: t1,
            localUpdatedAt: t1,
            cursor: SyncCursor(baseRev: 1, baseUpdatedAt: t1)
        )
        XCTAssertEqual(second, .rememberMtime)
    }

    func testRepeatedLocalEditsIncrementRevMonotonically() {
        var cursor = SyncCursor(baseRev: 1, baseUpdatedAt: t1)
        var rev: Int64 = 1
        for _ in 0..<3 {
            let step = SyncRules.afterFetch(
                dirty: true,
                remoteRev: rev,
                remoteUpdatedAt: cursor.baseUpdatedAt,
                localUpdatedAt: t2,
                cursor: cursor
            )
            guard case .upload(let next) = step else {
                XCTFail("应上传")
                return
            }
            rev = next
            cursor.baseRev = rev
        }
        XCTAssertEqual(rev, 4)
    }

    func testTodoMergeTakesRemoteNotesAndLocalStatus() {
        let base = makeTodo()
        let local = makeTodo(
            status: TodoStatus.done,
            rev: 1,
            updatedAt: "2026-01-02T00:00:00Z"
        )
        let remote = makeTodo(
            notes: "远端备注",
            rev: 2,
            updatedAt: "2026-01-03T00:00:00Z"
        )
        guard case .merged(let todo) = SyncRules.mergeTodos(base: base, local: local, remote: remote) else {
            XCTFail("应合并成功")
            return
        }
        XCTAssertEqual(todo.notes, "远端备注")
        XCTAssertEqual(todo.status, TodoStatus.done)
        XCTAssertEqual(todo.rev, 2)
        XCTAssertEqual(todo.updatedAt, "2026-01-03T00:00:00Z")
    }

    func testTodoMergeUnresolvedCases() {
        XCTAssertEqual(
            SyncRules.mergeTodos(
                base: makeTodo(notes: "a"),
                local: makeTodo(notes: "b"),
                remote: makeTodo(notes: "c")
            ),
            .unresolved
        )
        XCTAssertEqual(
            SyncRules.mergeTodos(base: nil, local: makeTodo(), remote: makeTodo()),
            .unresolved
        )
    }

    func testTodoMergeStatusAndTombstone() {
        let base = makeTodo()
        let local = makeTodo(status: TodoStatus.doing, purged: true)
        let remote = makeTodo(status: TodoStatus.done)
        guard case .merged(let todo) = SyncRules.mergeTodos(base: base, local: local, remote: remote) else {
            XCTFail("应合并成功")
            return
        }
        XCTAssertEqual(todo.status, TodoStatus.done)
        XCTAssertTrue(todo.purged)

        let terminated = makeTodo(status: TodoStatus.terminated)
        guard case .merged(let second) = SyncRules.mergeTodos(
            base: base,
            local: terminated,
            remote: remote
        ) else {
            XCTFail("应合并成功")
            return
        }
        XCTAssertEqual(second.status, TodoStatus.terminated)
    }

    func testTodoMergeDeadlineTakesSideThatSetIt() {
        let base = makeTodo()
        let local = makeTodo(plannedAt: "2026-02-01T12:00:00Z")
        let remote = makeTodo(title: "新标题")
        guard case .merged(let todo) = SyncRules.mergeTodos(base: base, local: local, remote: remote) else {
            XCTFail("应合并成功")
            return
        }
        XCTAssertEqual(todo.plannedAt, "2026-02-01T12:00:00Z")
        XCTAssertEqual(todo.title, "新标题")
    }

    private func makeTodo(
        notes: String = "",
        status: String = TodoStatus.todo,
        title: String = "任务",
        plannedAt: String? = nil,
        rev: Int64 = 1,
        updatedAt: String = "2026-01-01T00:00:00Z",
        purged: Bool = false
    ) -> Todo {
        Todo(
            id: "A",
            title: title,
            notes: notes,
            status: status,
            plannedAt: plannedAt,
            createdAt: "2026-01-01T00:00:00Z",
            updatedAt: updatedAt,
            rev: rev,
            purged: purged
        )
    }
}
