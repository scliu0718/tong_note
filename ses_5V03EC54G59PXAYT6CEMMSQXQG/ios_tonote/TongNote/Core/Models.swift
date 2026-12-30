import Foundation

enum ISO8601 {
    static func now() -> String {
        string(from: Date())
    }

    static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    static func date(from string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: string) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string)
    }

    static func startOfDayString(for date: Date, calendar: Calendar = .current) -> String {
        string(from: calendar.startOfDay(for: date))
    }
}

func newUUID() -> String {
    UUID().uuidString.uppercased()
}

enum NoteContentFormat {
    static let markdown = "markdown"
    static let richText = "richText"
}

struct Note: Codable, Identifiable, Hashable, Sendable {
    var id: String = newUUID()
    var title: String = ""
    var body: String = ""
    var createdAt: String = ISO8601.now()
    var updatedAt: String = ISO8601.now()
    var deletedAt: String?
    var tags: [String] = []
    var notebook: String = "工作日志"
    var pinned: Bool = false
    var contentFormat: String = NoteContentFormat.markdown
    var rev: Int64 = 0
    var purged: Bool = false

    var isTrashed: Bool { deletedAt != nil }

    var plainBody: String {
        contentFormat == NoteContentFormat.richText
            ? RichTextHTMLCodec.visibleText(body)
            : body
    }

    var snippet: String {
        let text = plainBody.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "空笔记" }
        return String(text.prefix(60))
    }

    enum CodingKeys: String, CodingKey {
        case id, title, body, createdAt, updatedAt, deletedAt, tags, notebook
        case pinned, contentFormat, rev, purged
    }

    init(
        id: String = newUUID(),
        title: String = "",
        body: String = "",
        createdAt: String = ISO8601.now(),
        updatedAt: String = ISO8601.now(),
        deletedAt: String? = nil,
        tags: [String] = [],
        notebook: String = "工作日志",
        pinned: Bool = false,
        contentFormat: String = NoteContentFormat.markdown,
        rev: Int64 = 0,
        purged: Bool = false
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.tags = tags
        self.notebook = notebook
        self.pinned = pinned
        self.contentFormat = contentFormat
        self.rev = rev
        self.purged = purged
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? newUUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ISO8601.now()
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? createdAt
        deletedAt = try c.decodeIfPresent(String.self, forKey: .deletedAt)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        notebook = try c.decodeIfPresent(String.self, forKey: .notebook) ?? "工作日志"
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        contentFormat = try c.decodeIfPresent(String.self, forKey: .contentFormat) ?? NoteContentFormat.markdown
        rev = try c.decodeIfPresent(Int64.self, forKey: .rev) ?? 0
        purged = try c.decodeIfPresent(Bool.self, forKey: .purged) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(body, forKey: .body)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        if let deletedAt {
            try c.encode(deletedAt, forKey: .deletedAt)
        } else {
            try c.encodeNil(forKey: .deletedAt)
        }
        try c.encode(tags, forKey: .tags)
        try c.encode(notebook, forKey: .notebook)
        try c.encode(pinned, forKey: .pinned)
        try c.encode(contentFormat, forKey: .contentFormat)
        try c.encode(rev, forKey: .rev)
        try c.encode(purged, forKey: .purged)
    }
}

enum TodoStatus {
    static let todo = "todo"
    static let doing = "doing"
    static let done = "done"
    static let terminated = "terminated"
}

struct Todo: Codable, Identifiable, Hashable, Sendable {
    var id: String = newUUID()
    var title: String = ""
    var notes: String = ""
    var status: String = TodoStatus.todo
    var plannedAt: String?
    var completedAt: String?
    var startedAt: String?
    var createdAt: String = ISO8601.now()
    var updatedAt: String = ISO8601.now()
    var order: Int64 = 0
    var rev: Int64 = 0
    var purged: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, title, notes, status, plannedAt, completedAt, startedAt
        case createdAt, updatedAt, order, rev, purged
    }

    init(
        id: String = newUUID(),
        title: String = "",
        notes: String = "",
        status: String = TodoStatus.todo,
        plannedAt: String? = nil,
        completedAt: String? = nil,
        startedAt: String? = nil,
        createdAt: String = ISO8601.now(),
        updatedAt: String = ISO8601.now(),
        order: Int64 = 0,
        rev: Int64 = 0,
        purged: Bool = false
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.status = status
        self.plannedAt = plannedAt
        self.completedAt = completedAt
        self.startedAt = startedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.order = order
        self.rev = rev
        self.purged = purged
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? newUUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? TodoStatus.todo
        plannedAt = try c.decodeIfPresent(String.self, forKey: .plannedAt)
        completedAt = try c.decodeIfPresent(String.self, forKey: .completedAt)
        startedAt = try c.decodeIfPresent(String.self, forKey: .startedAt)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ISO8601.now()
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? createdAt
        order = try c.decodeIfPresent(Int64.self, forKey: .order) ?? 0
        rev = try c.decodeIfPresent(Int64.self, forKey: .rev) ?? 0
        purged = try c.decodeIfPresent(Bool.self, forKey: .purged) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(notes, forKey: .notes)
        try c.encode(status, forKey: .status)
        if let plannedAt {
            try c.encode(plannedAt, forKey: .plannedAt)
        } else {
            try c.encodeNil(forKey: .plannedAt)
        }
        if let completedAt {
            try c.encode(completedAt, forKey: .completedAt)
        } else {
            try c.encodeNil(forKey: .completedAt)
        }
        if let startedAt {
            try c.encode(startedAt, forKey: .startedAt)
        } else {
            try c.encodeNil(forKey: .startedAt)
        }
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(order, forKey: .order)
        try c.encode(rev, forKey: .rev)
        try c.encode(purged, forKey: .purged)
    }
}
