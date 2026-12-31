import Foundation

@MainActor
enum AppBootstrap {
    private static var didBootstrap = false

    static func bootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true

        _ = TongStorage.shared
        TongStorage.shared.removeIfExists(TongStorage.shared.editorHTMLFile)
        BaiduPanConfig.shared.loadSecret()
        SyncCursorStore.shared.load()
        AvatarStore.shared.load()
        NotebookStore.shared.load()
        DeviceRegistry.shared.loadIdentity()
        AuthState.shared.restore()
        NoteStore.shared.load()
        TodoStore.shared.load()

        if AuthState.shared.isDemoMode {
            DemoData.seedIfNeeded()
        }
    }
}
