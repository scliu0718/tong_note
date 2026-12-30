import Combine
import Foundation

enum NotebookError: LocalizedError, Equatable {
    case empty
    case allReserved
    case tooLong
    case duplicate

    var errorDescription: String? {
        switch self {
        case .empty: return "笔记本名称不能为空"
        case .allReserved: return "「全部笔记」是内置项，不能用作笔记本名称"
        case .tooLong: return "笔记本名称最多 12 个字"
        case .duplicate: return "该笔记本已存在"
        }
    }
}

@MainActor
final class NotebookStore: ObservableObject {
    static let shared = NotebookStore()

    @Published private(set) var customNotebooks: [String] = []
    @Published private(set) var removedNotebooks: [String] = []

    private let storage = TongStorage.shared
    private let customKey = "customNotebooks"
    private let removedKey = "removedNotebooks"

    private init() {}

    var all: [String] {
        [Notebooks.all] + Notebooks.builtIn + customNotebooks
    }

    func load() {
        customNotebooks = storage.readStringList(key: customKey)
        removedNotebooks = storage.readStringList(key: removedKey)
    }

    @discardableResult
    func add(_ rawName: String) -> Result<Void, NotebookError> {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .failure(.empty) }
        if name == Notebooks.all { return .failure(.allReserved) }
        if name.count > 12 { return .failure(.tooLong) }
        if all.contains(name) { return .failure(.duplicate) }
        customNotebooks.append(name)
        removedNotebooks.removeAll(where: { $0 == name })
        storage.writeStringList(customNotebooks, key: customKey)
        storage.writeStringList(removedNotebooks, key: removedKey)
        return .success(())
    }

    func remove(_ name: String) {
        guard name != Notebooks.all, !Notebooks.isBuiltIn(name) else { return }
        customNotebooks.removeAll(where: { $0 == name })
        if !removedNotebooks.contains(name) {
            removedNotebooks.append(name)
        }
        storage.writeStringList(customNotebooks, key: customKey)
        storage.writeStringList(removedNotebooks, key: removedKey)
    }

    func applyCloud(names: [String], removed: [String]) {
        let cleanNames = names.filter {
            $0 != Notebooks.all && !Notebooks.isBuiltIn($0)
        }
        customNotebooks = Array(Set(cleanNames)).sorted()
        removedNotebooks = Array(Set(removed)).sorted()
        storage.writeStringList(customNotebooks, key: customKey)
        storage.writeStringList(removedNotebooks, key: removedKey)
    }
}
