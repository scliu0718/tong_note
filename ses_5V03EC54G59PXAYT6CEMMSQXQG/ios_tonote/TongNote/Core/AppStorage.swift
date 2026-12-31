import Combine
import Foundation

@MainActor
final class TongStorage: ObservableObject {
    static let shared = TongStorage()

    @Published private(set) var lastError: String?

    let rootURL: URL
    let attachmentsURL: URL
    let notesFile: URL
    let todosFile: URL
    let noteSyncFile: URL
    let todoSyncFile: URL
    let deviceFile: URL
    let tokenFile: URL
    let editorHTMLFile: URL
    let syncLogFile: URL

    var prefs: UserDefaults { .standard }

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let root = base.appendingPathComponent("tonote", isDirectory: true)
        let attachments = root.appendingPathComponent("attachments", isDirectory: true)
        rootURL = root
        attachmentsURL = attachments
        notesFile = root.appendingPathComponent("notes.json")
        todosFile = root.appendingPathComponent("todos.json")
        noteSyncFile = root.appendingPathComponent("note-sync.json")
        todoSyncFile = root.appendingPathComponent("todo-sync.json")
        deviceFile = root.appendingPathComponent("device.json")
        tokenFile = root.appendingPathComponent("baidupan-token.json")
        editorHTMLFile = attachments.appendingPathComponent("editor.html")
        syncLogFile = root.appendingPathComponent("sync-debug.log")
        ensureDirectories()
        prefs.register(defaults: [
            "avatar.id": "tong",
            "autoSyncEnabled": true
        ])
    }

    func ensureDirectories() {
        do {
            try FileManager.default.createDirectory(
                at: rootURL,
                withIntermediateDirectories: true
            )
            try FileManager.default.createDirectory(
                at: attachmentsURL,
                withIntermediateDirectories: true
            )
        } catch {
            record(error)
        }
    }

    func readJSON<T: Decodable>(_ type: T.Type, from url: URL, default defaultValue: T) -> T {
        guard FileManager.default.fileExists(atPath: url.path) else { return defaultValue }
        do {
            let data = try Data(contentsOf: url)
            if data.isEmpty { return defaultValue }
            return try AppJSON.decode(type, from: data)
        } catch {
            record(error)
            return defaultValue
        }
    }

    func readJSONOptional<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            if data.isEmpty { return nil }
            return try AppJSON.decode(type, from: data)
        } catch {
            record(error)
            return nil
        }
    }

    func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try AppJSON.encode(value)
            try data.write(to: url, options: .atomic)
            lastError = nil
        } catch {
            record(error)
            throw error
        }
    }

    func removeIfExists(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            record(error)
        }
    }

    func record(_ error: Error) {
        let message = error.localizedDescription
        lastError = message
        print("[TongNote] \(message)")
    }

    func readStringList(key: String) -> [String] {
        (prefs.string(forKey: key) ?? "")
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    func writeStringList(_ list: [String], key: String) {
        prefs.set(list.joined(separator: "\n"), forKey: key)
    }
}
