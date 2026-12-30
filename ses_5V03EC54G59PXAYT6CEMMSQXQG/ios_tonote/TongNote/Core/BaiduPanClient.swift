import CryptoKit
import Foundation

@MainActor
final class BaiduPanClient {
    static let shared = BaiduPanClient()

    private let userAgent = "pan.baidu.com"
    private let chunkSize = 4 * 1024 * 1024
    private let session: URLSession

    private var fsIdCache: [String: Int64] = [:]
    private var downloadByPathBlocked = false

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 180
        configuration.httpAdditionalHeaders = [
            "Accept-Language": "zh-CN,zh;q=0.9"
        ] as [AnyHashable: Any]
        session = URLSession(configuration: configuration)
    }

    // MARK: - OAuth

    func buildAuthorizeURL(state: String, display: String) -> String? {
        makeURL(
            BaiduPanConfig.authorizeURL,
            query: [
                ("response_type", "code"),
                ("client_id", BaiduPanConfig.shared.appKey),
                ("redirect_uri", BaiduPanConfig.redirectURI),
                ("scope", BaiduPanConfig.scope),
                ("display", display),
                ("state", state)
            ]
        )?.absoluteString
    }

    func exchangeCode(_ code: String) async throws -> BaiduPanToken {
        let url = makeURL(BaiduPanConfig.tokenURL, query: [])!
        let request = formRequest(
            url: url,
            fields: [
                ("grant_type", "authorization_code"),
                ("code", code),
                ("client_id", BaiduPanConfig.shared.appKey),
                ("client_secret", BaiduPanConfig.shared.appSecret),
                ("redirect_uri", BaiduPanConfig.redirectURI)
            ]
        )
        let (status, data) = try await execute(request)
        guard status < 400 else {
            throw BaiduPanError(message: "授权失败 HTTP \(status)")
        }
        guard !data.isEmpty else {
            throw BaiduPanError(message: "授权响应为空")
        }
        let parsed: BaiduTokenResponse
        do {
            parsed = try AppJSON.decode(BaiduTokenResponse.self, from: data)
        } catch {
            throw BaiduPanError(message: "授权响应解析失败")
        }
        guard parsed.error == nil, let accessToken = parsed.accessToken else {
            throw BaiduPanError(
                message: parsed.errorDescription ?? parsed.error ?? "授权失败"
            )
        }
        return BaiduPanToken(
            accessToken: accessToken,
            refreshToken: parsed.refreshToken ?? "",
            expiresIn: parsed.expiresIn ?? 0,
            scope: parsed.scope ?? ""
        )
    }

    func refresh(_ refreshToken: String = "") async throws -> BaiduPanToken {
        let tokenToUse = refreshToken.isEmpty
            ? (BaiduPanTokenStore.shared.current()?.refreshToken ?? "")
            : refreshToken
        let url = makeURL(BaiduPanConfig.tokenURL, query: [])!
        let request = formRequest(
            url: url,
            fields: [
                ("grant_type", "refresh_token"),
                ("refresh_token", tokenToUse),
                ("client_id", BaiduPanConfig.shared.appKey),
                ("client_secret", BaiduPanConfig.shared.appSecret)
            ]
        )
        let (status, data) = try await execute(request)
        guard status < 400 else {
            throw BaiduPanError(message: "刷新授权失败 HTTP \(status)")
        }
        guard !data.isEmpty else {
            throw BaiduPanError(message: "刷新响应为空")
        }
        let parsed: BaiduTokenResponse
        do {
            parsed = try AppJSON.decode(BaiduTokenResponse.self, from: data)
        } catch {
            throw BaiduPanError(message: "刷新响应解析失败")
        }
        guard parsed.error == nil, let accessToken = parsed.accessToken else {
            throw BaiduPanError(
                message: parsed.errorDescription ?? parsed.error ?? "刷新失败"
            )
        }
        return BaiduPanToken(
            accessToken: accessToken,
            refreshToken: parsed.refreshToken ?? tokenToUse,
            expiresIn: parsed.expiresIn ?? 0,
            scope: parsed.scope ?? ""
        )
    }

    func validToken() async throws -> String {
        guard let token = BaiduPanTokenStore.shared.current() else {
            throw BaiduPanError(message: "未登录")
        }
        if token.isExpired {
            let renewed = try await refresh(token.refreshToken)
            BaiduPanTokenStore.shared.save(renewed)
            return renewed.accessToken
        }
        return token.accessToken
    }

    // MARK: - 账号 / 配额

    func userInfo(token: String) async throws -> UserInfo {
        let url = makeURL(
            BaiduPanConfig.xpanAPI,
            query: [("method", "uinfo"), ("access_token", token)]
        )!
        let request = getRequest(url)
        let (status, data) = try await execute(request)
        guard status < 400, !data.isEmpty else {
            throw BaiduPanError(message: "获取账号信息失败 HTTP \(status)")
        }
        do {
            return try AppJSON.decode(UserInfo.self, from: data)
        } catch {
            throw BaiduPanError(message: "账号信息解析失败")
        }
    }

    func quota(token: String) async throws -> Quota {
        let url = makeURL(
            BaiduPanConfig.xpanAPI,
            query: [("method", "quota"), ("access_token", token)]
        )!
        let request = getRequest(url)
        let (status, data) = try await execute(request)
        guard status < 400, !data.isEmpty else {
            throw BaiduPanError(message: "获取网盘容量失败 HTTP \(status)")
        }
        do {
            return try AppJSON.decode(Quota.self, from: data)
        } catch {
            throw BaiduPanError(message: "网盘容量解析失败")
        }
    }

    // MARK: - 文件列表 / 下载 / 删除

    func listJsonFiles(dir: String, token: String) async throws -> [String: Int64] {
        var result: [String: Int64] = [:]
        var start = 0
        while start < 5000 {
            let url = makeURL(
                BaiduPanConfig.fileAPI,
                query: [
                    ("method", "list"),
                    ("access_token", token),
                    ("dir", dir),
                    ("limit", "200"),
                    ("start", String(start)),
                    ("order", "time"),
                    ("desc", "1")
                ]
            )!
            let (status, data) = try await execute(getRequest(url))
            if status >= 400 {
                throw BaiduPanError(message: "列目录失败 HTTP \(status)")
            }
            if data.isEmpty { break }
            let parsed: ListResponse
            do {
                parsed = try AppJSON.decode(ListResponse.self, from: data)
            } catch {
                let preview = String(decoding: data.prefix(200), as: UTF8.self)
                throw BaiduPanError(message: "列目录响应异常：\(preview)")
            }
            let errno = parsed.errno ?? 0
            if errno == -9 || errno == 31066 {
                return [:]
            }
            if errno != 0 {
                throw BaiduPanError(
                    message: "列目录失败 errno=\(errno) \(parsed.showMsg ?? "") dir=\(dir)"
                )
            }
            if parsed.list.isEmpty { break }
            for file in parsed.list {
                if file.fsId != 0 {
                    fsIdCache[file.path] = file.fsId
                }
                if file.isDir == 0 && file.path.hasSuffix(".json") {
                    let name = URL(fileURLWithPath: file.path)
                        .deletingPathExtension()
                        .lastPathComponent
                        .uppercased()
                    result[name] = file.serverMtime
                }
            }
            if parsed.list.count < 200 { break }
            start += parsed.list.count
        }
        return result
    }

    func downloadData(path: String, token: String) async throws -> Data {
        var lastError: Error?
        for attempt in 0..<3 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: UInt64(300 * attempt) * 1_000_000)
            }
            do {
                guard let link = try await obtainDlink(
                    path: path,
                    token: token,
                    refresh: attempt > 0
                ) else {
                    lastError = BaiduPanError(message: "文件不存在或无权下载：\(path)")
                    continue
                }
                var components = URLComponents(string: link)
                var items = components?.queryItems ?? []
                items.append(URLQueryItem(name: "access_token", value: token))
                components?.queryItems = items
                guard let realURL = components?.url else {
                    lastError = BaiduPanError(message: "下载直链无效：\(path)")
                    continue
                }
                let (status, data) = try await execute(getRequest(realURL))
                if status >= 400 {
                    lastError = BaiduPanError(message: "直链 HTTP \(status)：\(path)")
                } else if data.isEmpty {
                    lastError = BaiduPanError(message: "下载内容为空：\(path)")
                } else {
                    return data
                }
            } catch {
                lastError = error
            }
        }
        throw lastError ?? BaiduPanError(message: "下载失败：\(path)")
    }

    private func obtainDlink(path: String, token: String, refresh: Bool) async throws -> String? {
        if !refresh && !downloadByPathBlocked {
            let url = makeURL(
                BaiduPanConfig.fileAPI,
                query: [
                    ("method", "download"),
                    ("access_token", token),
                    ("path", path),
                    ("threshold", "0")
                ]
            )!
            if let (status, data) = try? await execute(getRequest(url)),
               status < 400, !data.isEmpty,
               let parsed = try? AppJSON.decode(DownloadResponse.self, from: data) {
                if let direct = parsed.list.first?.dlink ?? parsed.dlink, !direct.isEmpty {
                    return direct
                }
                if (parsed.errno ?? 0) != 0 || (parsed.list.first?.errno ?? 0) != 0 {
                    downloadByPathBlocked = true
                }
            }
        }

        var fsId: Int64?
        if refresh {
            fsId = await findFsId(path: path, token: token)
        } else {
            fsId = cachedFsId(path)
        }
        if fsId == nil {
            fsId = await findFsId(path: path, token: token)
        }
        if let fsId, let link = await dlinkByFsId(fsId: fsId, token: token) {
            return link
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        if let refreshed = await findFsId(path: path, token: token) {
            return await dlinkByFsId(fsId: refreshed, token: token)
        }
        return nil
    }

    private func cachedFsId(_ path: String) -> Int64? {
        if let value = fsIdCache[path] { return value }
        return fsIdCache.first(where: { $0.key.caseInsensitiveCompare(path) == .orderedSame })?.value
    }

    private func findFsId(path: String, token: String) async -> Int64? {
        guard let slash = path.lastIndex(of: "/"), slash > path.startIndex else { return nil }
        let dir = String(path[..<slash])
        var start = 0
        while start < 5000 {
            let url = makeURL(
                BaiduPanConfig.fileAPI,
                query: [
                    ("method", "list"),
                    ("access_token", token),
                    ("dir", dir),
                    ("limit", "200"),
                    ("start", String(start))
                ]
            )!
            guard let (status, data) = try? await execute(getRequest(url)),
                  status < 400, !data.isEmpty,
                  let parsed = try? AppJSON.decode(ListResponse.self, from: data),
                  (parsed.errno ?? 0) == 0, !parsed.list.isEmpty else {
                return nil
            }
            var hit: Int64?
            for file in parsed.list {
                if file.fsId != 0 {
                    fsIdCache[file.path] = file.fsId
                }
                if file.path.caseInsensitiveCompare(path) == .orderedSame, file.fsId != 0 {
                    hit = file.fsId
                }
            }
            if let hit { return hit }
            if parsed.list.count < 200 { return nil }
            start += parsed.list.count
        }
        return nil
    }

    private func dlinkByFsId(fsId: Int64, token: String) async -> String? {
        let url = makeURL(
            BaiduPanConfig.fileAPI,
            query: [
                ("method", "filemetas"),
                ("access_token", token),
                ("fsids", "[\(fsId)]"),
                ("dlink", "1")
            ]
        )!
        guard let (status, data) = try? await execute(getRequest(url)),
              status < 400, !data.isEmpty,
              let parsed = try? AppJSON.decode(FileMetasResponse.self, from: data),
              (parsed.errno ?? 0) == 0,
              let direct = parsed.info.first?.dlink,
              !direct.isEmpty else {
            return nil
        }
        return direct
    }

    func deleteRemote(path: String, token: String) async throws {
        let fileListData = try JSONSerialization.data(
            withJSONObject: [path],
            options: []
        )
        let fileList = String(decoding: fileListData, as: UTF8.self)
        let url = makeURL(
            BaiduPanConfig.fileAPI,
            query: [
                ("method", "filemanager"),
                ("opera", "delete"),
                ("access_token", token)
            ]
        )!
        let request = formRequest(
            url: url,
            fields: [("async", "0"), ("filelist", fileList)]
        )
        let (status, data) = try await execute(request)
        guard status < 400 else {
            throw BaiduPanError(message: "删除失败 HTTP \(status)")
        }
        if let errno = parseErrno(data), errno != 0, errno != -9, errno != 31066 {
            throw BaiduPanError(message: "删除失败 errno=\(errno)")
        }
    }

    // MARK: - 上传（分片）

    func uploadData(_ data: Data, path: String, token: String) async throws {
        var md5s: [String] = []
        var offset = 0
        while offset < data.count {
            let end = min(offset + chunkSize, data.count)
            md5s.append(md5Hex(data.subdata(in: offset..<end)))
            offset = end
        }
        let blockList = "[" + md5s.map { "\"\($0)\"" }.joined(separator: ",") + "]"

        let preURL = makeURL(
            BaiduPanConfig.fileAPI,
            query: [("method", "precreate"), ("access_token", token)]
        )!
        let preRequest = formRequest(
            url: preURL,
            fields: [
                ("path", path),
                ("size", String(data.count)),
                ("isdir", "0"),
                ("autoinit", "1"),
                ("block_list", blockList),
                ("rtype", "3")
            ]
        )
        let (preStatus, preData) = try await execute(preRequest)
        guard preStatus < 400 else {
            throw BaiduPanError(message: "precreate HTTP \(preStatus)")
        }
        guard !preData.isEmpty else {
            throw BaiduPanError(message: "precreate 响应为空")
        }
        let pre: PrecreateResponse
        do {
            pre = try AppJSON.decode(PrecreateResponse.self, from: preData)
        } catch {
            let preview = String(decoding: preData.prefix(200), as: UTF8.self)
            throw BaiduPanError(message: "precreate 响应异常：\(preview)")
        }
        guard let uploadID = pre.uploadIdValue else {
            let errno = pre.errno.map(String.init) ?? "未知"
            throw BaiduPanError(message: "precreate 缺 uploadid（errno=\(errno)）")
        }

        if pre.returnType != 2 {
            offset = 0
            var sequence = 0
            while offset < data.count {
                let end = min(offset + chunkSize, data.count)
                try await uploadChunk(
                    data.subdata(in: offset..<end),
                    path: path,
                    uploadID: uploadID,
                    sequence: sequence,
                    token: token
                )
                offset = end
                sequence += 1
            }
        }

        let createURL = makeURL(
            BaiduPanConfig.fileAPI,
            query: [("method", "create"), ("access_token", token)]
        )!
        let createRequest = formRequest(
            url: createURL,
            fields: [
                ("path", path),
                ("size", String(data.count)),
                ("isdir", "0"),
                ("uploadid", uploadID),
                ("block_list", blockList),
                ("rtype", "3")
            ]
        )
        let (createStatus, createData) = try await execute(createRequest)
        guard createStatus < 400, !createData.isEmpty else {
            throw BaiduPanError(message: "create 失败 HTTP \(createStatus)")
        }
        guard let created = try? AppJSON.decode(CreateResponse.self, from: createData) else {
            let preview = String(decoding: createData.prefix(200), as: UTF8.self)
            throw BaiduPanError(message: "create 失败：\(preview)")
        }
        if let errno = created.errno, errno != 0 {
            let preview = String(decoding: createData.prefix(200), as: UTF8.self)
            throw BaiduPanError(message: "create 失败：\(preview)")
        }
        if let fsId = created.fsId, fsId != 0 {
            fsIdCache[path] = fsId
        }
    }

    private func uploadChunk(
        _ chunk: Data,
        path: String,
        uploadID: String,
        sequence: Int,
        token: String
    ) async throws {
        let url = makeURL(
            BaiduPanConfig.superfile2,
            query: [
                ("method", "upload"),
                ("type", "tmpfile"),
                ("path", path),
                ("uploadid", uploadID),
                ("partseq", String(sequence)),
                ("access_token", token)
            ]
        )!
        let boundary = "TongNote-\(newUUID())"
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"blob\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        body.append(chunk)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (status, data) = try await execute(request)
        let text = String(decoding: data, as: UTF8.self)
        guard status >= 200 && status < 300 else {
            throw BaiduPanError(message: "分片上传失败 HTTP \(status)：\(text.prefix(160))")
        }
        if text.contains("error_code") || text.contains("error_msg") {
            throw BaiduPanError(message: "分片上传被拒 seq=\(sequence)：\(text.prefix(160))")
        }
        if let errno = parseErrno(data), errno != 0 {
            throw BaiduPanError(message: "分片上传 errno=\(errno) seq=\(sequence)")
        }
    }

    // MARK: - Helpers

    private func execute(_ request: URLRequest) async throws -> (Int, Data) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw BaiduPanError(message: "网络响应异常")
        }
        return (http.statusCode, data)
    }

    private func getRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    private func formRequest(url: URL, fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = fields
            .map { "\(formEncode($0.0))=\(formEncode($0.1))" }
            .joined(separator: "&")
            .data(using: .utf8)
        return request
    }

    private func makeURL(_ base: String, query: [(String, String)]) -> URL? {
        var components = URLComponents(string: base)
        components?.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        return components?.url
    }

    private func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func parseErrno(_ data: Data) -> Int? {
        guard let raw = try? JSONSerialization.jsonObject(with: data),
              let object = raw as? [String: Any],
              let value = object["errno"] as? NSNumber else {
            return nil
        }
        return value.intValue
    }

    private func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
