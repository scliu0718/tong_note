import Foundation

@MainActor
final class BaiduPanConfig {
    static let shared = BaiduPanConfig()

    static let authorizeURL = "https://openapi.baidu.com/oauth/2.0/authorize"
    static let tokenURL = "https://openapi.baidu.com/oauth/2.0/token"
    static let xpanAPI = "https://pan.baidu.com/rest/2.0/xpan/nas"
    static let fileAPI = "https://pan.baidu.com/rest/2.0/xpan/file"
    static let superfile2 = "https://c.pcs.baidu.com/rest/2.0/pcs/superfile2"
    static let redirectURI = "tongnote://oauth/callback"
    static let scope = "basic,netdisk"
    static let remoteRoot = "/apps/tong_log"

    struct Secret: Decodable {
        let appKey: String
        let appSecret: String
        let appID: String
    }

    private(set) var secret: Secret?

    var appKey: String { secret?.appKey ?? "" }
    var appSecret: String { secret?.appSecret ?? "" }
    var appID: String { secret?.appID ?? "" }
    var isConfigured: Bool { !appKey.isEmpty && !appSecret.isEmpty }

    private init() {}

    func loadSecret() {
        let candidates = secretCandidateURLs()
        for url in candidates {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url),
                  let decoded = try? AppJSON.decode(Secret.self, from: data) else {
                continue
            }
            secret = decoded
            return
        }
        secret = nil
    }

    private func secretCandidateURLs() -> [URL] {
        var urls: [URL] = []
        if let bundled = Bundle.main.url(forResource: "baidupan.secret", withExtension: "json") {
            urls.append(bundled)
        }
        if let path = ProcessInfo.processInfo.environment["TONOTE_BAIDUPAN_SECRET_FILE"],
           !path.isEmpty {
            urls.append(URL(fileURLWithPath: path))
        }
        urls.append(TongStorage.shared.rootURL.appendingPathComponent("baidupan.secret.json"))
        if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            urls.append(documents.appendingPathComponent("baidupan.secret.json"))
        }
        return urls
    }
}
