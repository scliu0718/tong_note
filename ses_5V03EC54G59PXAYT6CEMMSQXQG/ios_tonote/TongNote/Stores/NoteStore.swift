import Combine
import Foundation

@MainActor
final class NoteStore: ObservableObject {
    static let shared = NoteStore()

    @Published private(set) var notes: [Note] = []

    private let storage = TongStorage.shared
    private let cursors = SyncCursorStore.shared
    private let syncEngine = SyncEngine.shared
    private let attachments = AttachmentStore.shared

    static let trashRetentionDays = 30

    private init() {}

    var activeNotes: [Note] {
        notes
            .filter { !$0.purged && !$0.isTrashed }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var contentNotes: [Note] {
        activeNotes.filter {
            $0.id.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) != .orderedSame
        }
    }

    var trashNotes: [Note] {
        notes
            .filter { $0.isTrashed && !$0.purged }
            .sorted { ($0.deletedAt ?? "") > ($1.deletedAt ?? "") }
    }

    var allTags: [String] {
        Array(
            Set(
                notes
                    .filter {
                        !$0.purged
                            && $0.id.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) != .orderedSame
                    }
                    .flatMap(\.tags)
            )
        ).sorted()
    }

    func note(id: String) -> Note? {
        notes.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })
    }

    private func markChanged(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        for id in ids {
            cursors.markDirty(id, isTodo: false)
        }
        let quickChanged = ids.contains {
            $0.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) == .orderedSame
        }
        syncEngine.scheduleNotesUpload(quick: quickChanged)
    }

    func load() {
        notes = storage.readJSON([Note].self, from: storage.notesFile, default: [])
        let before = notes.count
        ensureQuickSyncNote()
        if notes.count != before {
            save()
        }
        purgeExpiredTrash()
    }

    func save() {
        do {
            try storage.writeJSON(notes, to: storage.notesFile)
        } catch {
            // TongStorage 已记录真实错误，界面仍保留内存数据。
        }
    }

    @discardableResult
    func addNote(notebook: String) -> Note {
        let note = Note(
            id: newUUID(),
            notebook: notebook,
            contentFormat: NoteContentFormat.richText
        )
        notes.insert(note, at: 0)
        save()
        markChanged([note.id])
        return note
    }

    func update(_ note: Note) {
        replace(note)
        save()
        markChanged([note.id])
    }

    /// 同步引擎写回入口：不标脏，避免同步风暴。
    func upsert(_ note: Note) {
        replace(note)
        save()
    }

    func updateTitle(_ id: String, title: String) {
        mutate(id) {
            $0.title = title
            $0.updatedAt = ISO8601.now()
        }
    }

    func updateContent(_ id: String, body: String, format: String) {
        mutate(id) {
            $0.body = body
            $0.contentFormat = format
            $0.updatedAt = ISO8601.now()
        }
    }

    func setNotebook(_ id: String, notebook: String) {
        mutate(id) {
            $0.notebook = notebook
            $0.updatedAt = ISO8601.now()
        }
    }

    func addTag(_ id: String, tag: String) {
        mutate(id) { note in
            if !note.tags.contains(tag) {
                note.tags.append(tag)
                note.updatedAt = ISO8601.now()
            }
        }
    }

    func removeTag(_ id: String, tag: String) {
        mutate(id) {
            $0.tags.removeAll(where: { $0 == tag })
            $0.updatedAt = ISO8601.now()
        }
    }

    func removeTagEverywhere(_ tag: String) {
        let ids = notes
            .filter { $0.tags.contains(tag) }
            .map(\.id)
        guard !ids.isEmpty else { return }
        notes = notes.map { note in
            var copy = note
            copy.tags.removeAll(where: { $0 == tag })
            return copy
        }
        save()
        markChanged(ids)
    }

    func togglePin(_ id: String) {
        mutate(id) {
            $0.pinned.toggle()
            $0.updatedAt = ISO8601.now()
        }
    }

    func moveToTrash(_ id: String) {
        mutate(id) {
            let now = ISO8601.now()
            $0.deletedAt = now
            $0.updatedAt = now
            $0.pinned = false
        }
    }

    func restore(_ id: String) {
        mutate(id) {
            $0.deletedAt = nil
            $0.updatedAt = ISO8601.now()
        }
    }

    func permanentlyDelete(_ id: String) {
        mutate(id) {
            $0.purged = true
            $0.updatedAt = ISO8601.now()
        }
        attachments.removeAttachmentsIfUnreferenced(noteId: id)
    }

    @discardableResult
    func purgeExpiredTrash(now: Date = Date()) -> Int {
        let cutoff = now.addingTimeInterval(-TimeInterval(Self.trashRetentionDays * 86_400))
        let expiredIDs = notes.compactMap { note -> String? in
            guard note.isTrashed, !note.purged,
                  note.id.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) != .orderedSame,
                  let deleted = ISO8601.date(from: note.deletedAt),
                  deleted <= cutoff else {
                return nil
            }
            return note.id
        }
        if expiredIDs.isEmpty { return 0 }
        let ids = Set(expiredIDs.map { $0.uppercased() })
        let stamp = ISO8601.now()
        notes = notes.map { note in
            var copy = note
            if ids.contains(note.id.uppercased()) {
                copy.purged = true
                copy.updatedAt = stamp
            }
            return copy
        }
        save()
        expiredIDs.forEach { attachments.removeAttachmentsIfUnreferenced(noteId: $0) }
        markChanged(expiredIDs)
        return expiredIDs.count
    }

    func moveNotes(fromNotebook: String, toNotebook: String) {
        let ids = notes
            .filter { !$0.purged && $0.notebook == fromNotebook }
            .map(\.id)
        guard !ids.isEmpty else { return }
        let now = ISO8601.now()
        notes = notes.map { note in
            var copy = note
            if !copy.purged && copy.notebook == fromNotebook {
                copy.notebook = toNotebook
                copy.updatedAt = now
            }
            return copy
        }
        save()
        markChanged(ids)
    }

    private func ensureQuickSyncNote() {
        if note(id: QUICK_SYNC_NOTE_ID) == nil {
            notes.append(
                Note(
                    id: QUICK_SYNC_NOTE_ID,
                    title: "快同步",
                    body: "",
                    notebook: Notebooks.all,
                    contentFormat: NoteContentFormat.richText
                )
            )
        }
    }

    private func replace(_ note: Note) {
        if let index = notes.firstIndex(where: {
            $0.id.caseInsensitiveCompare(note.id) == .orderedSame
        }) {
            notes[index] = note
        } else {
            notes.append(note)
        }
    }

    private func mutate(_ id: String, _ transform: (inout Note) -> Void) {
        guard let index = notes.firstIndex(where: {
            $0.id.caseInsensitiveCompare(id) == .orderedSame
        }) else {
            return
        }
        transform(&notes[index])
        let changedID = notes[index].id
        save()
        markChanged([changedID])
    }
}
