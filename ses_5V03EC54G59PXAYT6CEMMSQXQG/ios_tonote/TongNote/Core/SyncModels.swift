import Foundation

let QUICK_SYNC_NOTE_ID = "E1C2D3A4-B5F6-47C8-9D0E-1F2A3B4C5D6E"

struct SyncCursor: Codable, Equatable, Sendable {
    var baseRev: Int64 = 0
    var baseUpdatedAt: String?
    var serverMtime: Int64?
    var dirty: Bool = false
    var uploadedAttachments: [String] = []
    var baseTodo: Todo?

    enum CodingKeys: String, CodingKey {
        case baseRev, baseUpdatedAt, serverMtime, dirty, uploadedAttachments, baseTodo
    }

    init(
        baseRev: Int64 = 0,
        baseUpdatedAt: String? = nil,
        serverMtime: Int64? = nil,
        dirty: Bool = false,
        uploadedAttachments: [String] = [],
        baseTodo: Todo? = nil
    ) {
        self.baseRev = baseRev
        self.baseUpdatedAt = baseUpdatedAt
        self.serverMtime = serverMtime
        self.dirty = dirty
        self.uploadedAttachments = uploadedAttachments
        self.baseTodo = baseTodo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baseRev = try c.decodeIfPresent(Int64.self, forKey: .baseRev) ?? 0
        baseUpdatedAt = try c.decodeIfPresent(String.self, forKey: .baseUpdatedAt)
        serverMtime = try c.decodeIfPresent(Int64.self, forKey: .serverMtime)
        dirty = try c.decodeIfPresent(Bool.self, forKey: .dirty) ?? false
        uploadedAttachments = try c.decodeIfPresent([String].self, forKey: .uploadedAttachments) ?? []
        baseTodo = try c.decodeIfPresent(Todo.self, forKey: .baseTodo)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(baseRev, forKey: .baseRev)
        if let baseUpdatedAt {
            try c.encode(baseUpdatedAt, forKey: .baseUpdatedAt)
        } else {
            try c.encodeNil(forKey: .baseUpdatedAt)
        }
        if let serverMtime {
            try c.encode(serverMtime, forKey: .serverMtime)
        } else {
            try c.encodeNil(forKey: .serverMtime)
        }
        try c.encode(dirty, forKey: .dirty)
        try c.encode(uploadedAttachments, forKey: .uploadedAttachments)
        if let baseTodo {
            try c.encode(baseTodo, forKey: .baseTodo)
        } else {
            try c.encodeNil(forKey: .baseTodo)
        }
    }
}

struct DeviceRecord: Codable, Identifiable, Hashable, Sendable {
    var deviceId: String
    var deviceName: String = ""
    var sessionId: String = ""
    var kicked: Bool = false

    var id: String { deviceId }

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case deviceName = "device_name"
        case sessionId = "session_id"
        case kicked
    }

    init(deviceId: String, deviceName: String = "", sessionId: String = "", kicked: Bool = false) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.sessionId = sessionId
        self.kicked = kicked
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId) ?? newUUID()
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? ""
        sessionId = try c.decodeIfPresent(String.self, forKey: .sessionId) ?? ""
        kicked = try c.decodeIfPresent(Bool.self, forKey: .kicked) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deviceId, forKey: .deviceId)
        try c.encode(deviceName, forKey: .deviceName)
        try c.encode(sessionId, forKey: .sessionId)
        try c.encode(kicked, forKey: .kicked)
    }
}

struct LocalDeviceIdentity: Codable, Equatable, Sendable {
    var deviceId: String = newUUID()
    var sessionId: String = ""
    var deviceName: String = ""

    enum CodingKeys: String, CodingKey {
        case deviceId, sessionId, deviceName
    }

    init(deviceId: String = newUUID(), sessionId: String = "", deviceName: String = "") {
        self.deviceId = deviceId
        self.sessionId = sessionId
        self.deviceName = deviceName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId) ?? newUUID()
        sessionId = try c.decodeIfPresent(String.self, forKey: .sessionId) ?? ""
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deviceId, forKey: .deviceId)
        try c.encode(sessionId, forKey: .sessionId)
        try c.encode(deviceName, forKey: .deviceName)
    }
}

enum Notebooks {
    static let all = "全部笔记"
    static let work = "工作日志"
    static let reading = "读书笔记"
    static let invest = "投资研究"
    static let idea = "灵感速记"

    static let builtIn: [String] = [work, reading, invest, idea]

    static func isBuiltIn(_ name: String) -> Bool {
        builtIn.contains(name)
    }
}

struct AvatarPreset: Identifiable, Hashable, Sendable {
    let id: String
    let glyph: String
    let color1: UInt32
    let color2: UInt32
    let isSymbol: Bool

    init(id: String, glyph: String, color1: UInt32, color2: UInt32, isSymbol: Bool = false) {
        self.id = id
        self.glyph = glyph
        self.color1 = color1
        self.color2 = color2
        self.isSymbol = isSymbol
    }
}

enum AvatarPresets {
    static let list: [AvatarPreset] = [
        AvatarPreset(id: "tong", glyph: "同", color1: 0x19B46A, color2: 0x0E8A48),
        AvatarPreset(id: "leaf", glyph: "leaf.fill", color1: 0x34C77B, color2: 0x0E8A48, isSymbol: true),
        AvatarPreset(id: "note", glyph: "note.text", color1: 0x3AA0FF, color2: 0x0B68D6, isSymbol: true),
        AvatarPreset(id: "book", glyph: "book.closed.fill", color1: 0x8B7BF0, color2: 0x5B45D6, isSymbol: true),
        AvatarPreset(id: "pen", glyph: "pencil", color1: 0xF5A623, color2: 0xD97A06, isSymbol: true),
        AvatarPreset(id: "star", glyph: "star.fill", color1: 0xF2C14E, color2: 0xD9930B, isSymbol: true),
        AvatarPreset(id: "moon", glyph: "moon.stars.fill", color1: 0x5B7FB5, color2: 0x2F4C7E, isSymbol: true),
        AvatarPreset(id: "heart", glyph: "heart.fill", color1: 0xEF7A85, color2: 0xD0465C, isSymbol: true)
    ]

    static func byId(_ id: String) -> AvatarPreset {
        list.first(where: { $0.id == id }) ?? list[0]
    }
}

enum SyncScope: Hashable, Sendable {
    case all
    case notes
    case oneNote(String)
    case dirtyNotes
    case todos
    case dirtyTodos
    case oneTodo(String)
}
