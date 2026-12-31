import SwiftUI

struct RootView: View {
    @EnvironmentObject private var auth: AuthState
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("autoSyncEnabled") private var autoSyncEnabled = true

    var body: some View {
        Group {
            if auth.signedIn {
                MainTabView()
            } else {
                LoginView()
            }
        }
        .background(TNColor.background)
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background, auth.signedIn, !auth.isDemoMode else { return }
            Task {
                await sync.flushNotes()
                await sync.request(.dirtyTodos, priority: false)
            }
        }
        .task(id: auth.signedIn) {
            await runPeriodicSync()
        }
    }

    private func runPeriodicSync() async {
        while !Task.isCancelled, auth.signedIn, !auth.isDemoMode {
            await auth.refreshAccount()
            if autoSyncEnabled {
                await sync.syncRound()
            }
            let wait: UInt64 = sync.status.state == .failed ? 10 : 45
            do {
                try await Task.sleep(nanoseconds: wait * 1_000_000_000)
            } catch {
                return
            }
        }
    }
}
