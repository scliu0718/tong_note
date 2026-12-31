import Foundation
import UIKit

@MainActor
final class DeviceRegistry {
    static let shared = DeviceRegistry()

    private(set) var identity = LocalDeviceIdentity()

    private let storage = TongStorage.shared
    private let client = BaiduPanClient.shared
    private let devicesDir = "\(BaiduPanConfig.remoteRoot)/devices"

    private init() {}

    func loadIdentity() {
        identity = storage.readJSON(
            LocalDeviceIdentity.self,
            from: storage.deviceFile,
            default: LocalDeviceIdentity()
        )
        if identity.deviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            identity.deviceName = UIDevice.current.name
            if identity.deviceName.isEmpty { identity.deviceName = "iPhone" }
        }
        saveIdentity()
    }

    func saveIdentity() {
        do {
            try storage.writeJSON(identity, to: storage.deviceFile)
        } catch {
            // TongStorage 已记录错误。
        }
    }

    func beginLogin(token: String) async {
        identity.sessionId = newUUID()
        saveIdentity()
        let record = DeviceRecord(
            deviceId: identity.deviceId,
            deviceName: identity.deviceName,
            sessionId: identity.sessionId,
            kicked: false
        )
        do {
            let json = try AppJSON.encodeString(record)
            try await client.uploadData(
                Data(json.utf8),
                path: "\(devicesDir)/\(identity.deviceId).json",
                token: token
            )
        } catch {
            print("[TongNote] 设备登记失败：\(error.localizedDescription)")
        }
    }

    func ensureNotKicked(token: String) async throws {
        let path = "\(devicesDir)/\(identity.deviceId).json"
        guard let data = try? await client.downloadData(path: path, token: token),
              let remote = try? AppJSON.decode(DeviceRecord.self, from: data) else {
            return
        }
        if remote.kicked && remote.sessionId == identity.sessionId {
            throw DeviceKickedError(message: "本机已在其他设备被下线")
        }
    }

    func listDevices(token: String) async throws -> [DeviceRecord] {
        let files = try await client.listJsonFiles(dir: devicesDir, token: token)
        var records: [DeviceRecord] = []
        for name in files.keys.sorted() {
            do {
                let data = try await client.downloadData(
                    path: "\(devicesDir)/\(name).json",
                    token: token
                )
                records.append(try AppJSON.decode(DeviceRecord.self, from: data))
            } catch {
                records.append(DeviceRecord(deviceId: name, deviceName: "未命名设备"))
            }
        }
        if !records.contains(where: { $0.deviceId == identity.deviceId }) {
            records.append(
                DeviceRecord(
                    deviceId: identity.deviceId,
                    deviceName: identity.deviceName,
                    sessionId: identity.sessionId,
                    kicked: false
                )
            )
        }
        return records.sorted { lhs, rhs in
            let leftSelf = lhs.deviceId == identity.deviceId
            let rightSelf = rhs.deviceId == identity.deviceId
            if leftSelf != rightSelf { return leftSelf }
            return lhs.deviceName.localizedCompare(rhs.deviceName) == .orderedAscending
        }
    }

    func kick(deviceId: String, token: String) async throws {
        guard deviceId != identity.deviceId else { return }
        guard deviceId.range(of: "^[A-Za-z0-9-]{8,80}$", options: .regularExpression) != nil else {
            throw BaiduPanError(message: "设备标识不合法")
        }
        let path = "\(devicesDir)/\(deviceId).json"
        let data = try await client.downloadData(path: path, token: token)
        var record = try AppJSON.decode(DeviceRecord.self, from: data)
        record.kicked = true
        let json = try AppJSON.encodeString(record)
        try await client.uploadData(Data(json.utf8), path: path, token: token)
    }
}
