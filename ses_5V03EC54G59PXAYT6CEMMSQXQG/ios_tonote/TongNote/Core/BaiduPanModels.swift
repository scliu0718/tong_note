import Foundation

struct BaiduPanError: LocalizedError, Equatable {
    let message: String

    var errorDescription: String? { message }
}

struct DeviceKickedError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

struct BaiduTokenResponse: Decodable {
    var accessToken: String?
    var refreshToken: String?
    var expiresIn: Int64?
    var scope: String?
    var error: String?
    var errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case scope, error
        case errorDescription = "error_description"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken)
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken)
        expiresIn = try c.decodeIfPresent(Int64.self, forKey: .expiresIn)
        scope = try c.decodeIfPresent(String.self, forKey: .scope)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        errorDescription = try c.decodeIfPresent(String.self, forKey: .errorDescription)
    }
}

struct BaiduPanToken: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresIn: Int64 = 0
    var scope: String = ""
    var createdAt: String = ISO8601.now()

    enum CodingKeys: String, CodingKey {
        case accessToken, refreshToken, expiresIn, scope, createdAt
    }

    var isExpired: Bool {
        guard let created = ISO8601.date(from: createdAt) else { return true }
        let expiry = created.addingTimeInterval(TimeInterval(expiresIn - 5 * 60))
        return Date() > expiry
    }

    init(
        accessToken: String,
        refreshToken: String,
        expiresIn: Int64 = 0,
        scope: String = "",
        createdAt: String = ISO8601.now()
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresIn = expiresIn
        self.scope = scope
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accessToken = try c.decode(String.self, forKey: .accessToken)
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken) ?? ""
        expiresIn = try c.decodeIfPresent(Int64.self, forKey: .expiresIn) ?? 0
        scope = try c.decodeIfPresent(String.self, forKey: .scope) ?? ""
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ISO8601.now()
    }
}

struct UserInfo: Codable, Equatable {
    var errno: Int?
    var baiduName: String?
    var netdiskName: String?
    var uk: Int64?
    var avatarUrl: String?

    var displayName: String {
        if let name = baiduName, !name.isEmpty { return name }
        if let name = netdiskName, !name.isEmpty { return name }
        if let uk { return String(uk) }
        return ""
    }

    enum CodingKeys: String, CodingKey {
        case errno
        case baiduName = "baidu_name"
        case netdiskName = "netdisk_name"
        case uk
        case avatarUrl = "avatar_url"
    }

    init(
        errno: Int? = nil,
        baiduName: String? = nil,
        netdiskName: String? = nil,
        uk: Int64? = nil,
        avatarUrl: String? = nil
    ) {
        self.errno = errno
        self.baiduName = baiduName
        self.netdiskName = netdiskName
        self.uk = uk
        self.avatarUrl = avatarUrl
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        errno = try c.decodeIfPresent(Int.self, forKey: .errno)
        baiduName = try c.decodeIfPresent(String.self, forKey: .baiduName)
        netdiskName = try c.decodeIfPresent(String.self, forKey: .netdiskName)
        uk = try c.decodeIfPresent(Int64.self, forKey: .uk)
        avatarUrl = try c.decodeIfPresent(String.self, forKey: .avatarUrl)
    }
}

struct Quota: Codable, Equatable {
    var total: Int64 = 0
    var used: Int64 = 0

    enum CodingKeys: String, CodingKey {
        case total, used
    }

    init(total: Int64 = 0, used: Int64 = 0) {
        self.total = total
        self.used = used
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = try c.decodeIfPresent(Int64.self, forKey: .total) ?? 0
        used = try c.decodeIfPresent(Int64.self, forKey: .used) ?? 0
    }
}

struct FileMeta: Decodable {
    var fsId: Int64 = 0
    var path: String = ""
    var isDir: Int = 0
    var size: Int64 = 0
    var serverMtime: Int64 = 0

    enum CodingKeys: String, CodingKey {
        case fsId = "fs_id"
        case path
        case isDir = "isdir"
        case size
        case serverMtime = "server_mtime"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fsId = try c.decodeIfPresent(Int64.self, forKey: .fsId) ?? 0
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        isDir = try c.decodeIfPresent(Int.self, forKey: .isDir) ?? 0
        size = try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0
        serverMtime = try c.decodeIfPresent(Int64.self, forKey: .serverMtime) ?? 0
    }
}

struct ListResponse: Decodable {
    var errno: Int?
    var showMsg: String?
    var list: [FileMeta] = []

    enum CodingKeys: String, CodingKey {
        case errno
        case showMsg = "show_msg"
        case list
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        errno = try c.decodeIfPresent(Int.self, forKey: .errno)
        showMsg = try c.decodeIfPresent(String.self, forKey: .showMsg)
        list = try c.decodeIfPresent([FileMeta].self, forKey: .list) ?? []
    }
}

struct FlexibleString: Decodable {
    let value: String

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let string = try? c.decode(String.self) {
            value = string
        } else if let int = try? c.decode(Int64.self) {
            value = String(int)
        } else if let decimal = try? c.decode(Decimal.self) {
            value = NSDecimalNumber(decimal: decimal).stringValue
        } else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(codingPath: [], debugDescription: "uploadid 既不是字符串也不是数字")
            )
        }
    }
}

struct PrecreateResponse: Decodable {
    var errno: Int?
    var uploadid: FlexibleString?
    var returnType: Int?

    var uploadIdValue: String? { uploadid?.value }

    enum CodingKeys: String, CodingKey {
        case errno, uploadid
        case returnType = "return_type"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        errno = try c.decodeIfPresent(Int.self, forKey: .errno)
        uploadid = try c.decodeIfPresent(FlexibleString.self, forKey: .uploadid)
        returnType = try c.decodeIfPresent(Int.self, forKey: .returnType)
    }
}

struct CreateResponse: Decodable {
    var errno: Int?
    var fsId: Int64?
    var path: String?

    enum CodingKeys: String, CodingKey {
        case errno
        case fsId = "fs_id"
        case path
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        errno = try c.decodeIfPresent(Int.self, forKey: .errno)
        fsId = try c.decodeIfPresent(Int64.self, forKey: .fsId)
        path = try c.decodeIfPresent(String.self, forKey: .path)
    }
}

struct DownloadMeta: Decodable {
    var errno: Int?
    var dlink: String?

    enum CodingKeys: String, CodingKey {
        case errno, dlink
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        errno = try c.decodeIfPresent(Int.self, forKey: .errno)
        dlink = try c.decodeIfPresent(String.self, forKey: .dlink)
    }
}

struct DownloadResponse: Decodable {
    var errno: Int?
    var showMsg: String?
    var dlink: String?
    var list: [DownloadMeta] = []

    enum CodingKeys: String, CodingKey {
        case errno
        case showMsg = "show_msg"
        case dlink
        case list
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        errno = try c.decodeIfPresent(Int.self, forKey: .errno)
        showMsg = try c.decodeIfPresent(String.self, forKey: .showMsg)
        dlink = try c.decodeIfPresent(String.self, forKey: .dlink)
        list = try c.decodeIfPresent([DownloadMeta].self, forKey: .list) ?? []
    }
}

struct FileMetasResponse: Decodable {
    var errno: Int?
    var info: [DownloadMeta] = []

    enum CodingKeys: String, CodingKey {
        case errno, info
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        errno = try c.decodeIfPresent(Int.self, forKey: .errno)
        info = try c.decodeIfPresent([DownloadMeta].self, forKey: .info) ?? []
    }
}
