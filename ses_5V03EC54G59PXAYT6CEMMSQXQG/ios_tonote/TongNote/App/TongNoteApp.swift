import SwiftUI

@main
@MainActor
struct TongNoteApp: App {
    @StateObject private var auth = AuthState.shared
    @StateObject private var notes = NoteStore.shared
    @StateObject private var todos = TodoStore.shared
    @StateObject private var avatars = AvatarStore.shared
    @StateObject private var notebooks = NotebookStore.shared
    @StateObject private var cursors = SyncCursorStore.shared
    @StateObject private var sync = SyncEngine.shared

    init() {
        AppBootstrap.bootstrap()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(notes)
                .environmentObject(todos)
                .environmentObject(avatars)
                .environmentObject(notebooks)
                .environmentObject(cursors)
                .environmentObject(sync)
                .preferredColorScheme(.light)
        }
    }
}
