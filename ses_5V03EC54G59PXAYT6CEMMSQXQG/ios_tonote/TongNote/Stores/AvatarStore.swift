import Combine
import Foundation

@MainActor
final class AvatarStore: ObservableObject {
    static let shared = AvatarStore()

    @Published private(set) var currentId: String = "tong"

    private let storage = TongStorage.shared

    private init() {}

    func load() {
        currentId = storage.prefs.string(forKey: "avatar.id") ?? "tong"
    }

    func select(_ id: String) {
        currentId = id
        storage.prefs.set(id, forKey: "avatar.id")
    }

    func current() -> AvatarPreset {
        AvatarPresets.byId(currentId)
    }
}
