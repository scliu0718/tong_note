import SwiftUI

enum AppTab: Hashable {
    case notes
    case todos
    case me
}

enum AppRoute: Hashable {
    case editor(String)
    case sync
    case trash
    case devices
    case guide
}

struct MainTabView: View {
    @EnvironmentObject private var auth: AuthState
    @EnvironmentObject private var todos: TodoStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var selectedTab: AppTab = .notes
    @State private var path: [AppRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch selectedTab {
                case .notes:
                    NotesView(
                        onOpenNote: { path.append(.editor($0)) },
                        onOpenTodo: { selectedTab = .todos },
                        onOpenMe: { selectedTab = .me }
                    )
                case .todos:
                    TodoView()
                case .me:
                    MeView(
                        onOpenSync: { path.append(.sync) },
                        onOpenDevices: { path.append(.devices) },
                        onOpenTrash: { path.append(.trash) },
                        onOpenGuide: { path.append(.guide) },
                        onLogout: { auth.signOut() }
                    )
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomBar
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .editor(let noteID):
                    EditorView(noteID: noteID)
                case .sync:
                    SyncView()
                case .trash:
                    TrashView()
                case .devices:
                    DevicesView()
                case .guide:
                    GuideView()
                }
            }
        }
        .onChange(of: selectedTab) { oldTab, newTab in
            guard !auth.isDemoMode else { return }
            if oldTab == .todos && newTab != .todos {
                Task { await sync.request(.dirtyTodos, priority: false) }
            }
            if newTab == .notes {
                Task { await sync.request(.notes) }
            } else if newTab == .todos {
                Task { await sync.request(.todos) }
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            TopBarDivider()
            HStack(spacing: 6) {
                tabButton(
                    tab: .notes,
                    label: "笔记",
                    icon: "doc.text",
                    badge: 0
                )
                tabButton(
                    tab: .todos,
                    label: "任务",
                    icon: "checkmark.circle",
                    badge: todos.overdueCount
                )
                tabButton(
                    tab: .me,
                    label: "我的",
                    icon: "person",
                    badge: 0
                )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(
            Color(hex: 0xFAFAFB)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func tabButton(
        tab: AppTab,
        label: String,
        icon: String,
        badge: Int
    ) -> some View {
        let selected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 25, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? TNColor.green : TNColor.textPrimary)
                        .frame(width: 34, height: 30)
                    if badge > 0 {
                        OverdueCountBadge(count: badge)
                            .offset(x: 10, y: -4)
                    }
                }
                Text(label)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? TNColor.greenHover : TNColor.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(selected ? TNColor.greenTint : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
