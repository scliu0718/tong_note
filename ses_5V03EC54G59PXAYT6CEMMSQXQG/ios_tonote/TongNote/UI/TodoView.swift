import Foundation
import SwiftUI

private enum TodoFilter: String, CaseIterable {
    case all
    case open

    var label: String {
        self == .all ? "全部" : "仅未完成"
    }
}

private enum TodoSheet: Identifiable {
    case edit(Todo)
    case create(String)

    var id: String {
        switch self {
        case .edit(let todo): return "edit-\(todo.id)"
        case .create: return "create"
        }
    }
}

struct TodoView: View {
    @EnvironmentObject private var todoStore: TodoStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var filter: TodoFilter = .all
    @State private var newTitle = ""
    @State private var activeSheet: TodoSheet?
    @State private var pendingDelete: Todo?

    var body: some View {
        VStack(spacing: 0) {
            header
            TopBarDivider()
            statsRow
            filterRow
            todoList
            quickAddBar
        }
        .background(TNColor.background.ignoresSafeArea())
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .edit(let todo):
                TodoEditSheet(
                    todoID: todo.id,
                    initialTitle: todo.title,
                    initialNotes: todo.notes,
                    initialDate: ISO8601.date(from: todo.plannedAt),
                    readOnly: isReadOnly(todo),
                    confirmLabel: "保存",
                    onSave: { title, notes, date in
                        if !isReadOnly(todo) {
                            todoStore.updateTitle(todo.id, title: title)
                            todoStore.setNotes(todo.id, notes: notes)
                            todoStore.setPlannedAt(todo.id, date: date)
                        }
                        activeSheet = nil
                    },
                    onCancel: { activeSheet = nil }
                )
            case .create(let initialTitle):
                TodoEditSheet(
                    todoID: nil,
                    initialTitle: initialTitle,
                    initialNotes: "",
                    initialDate: nil,
                    readOnly: false,
                    confirmLabel: "创建",
                    onSave: { title, notes, date in
                        let item = todoStore.add(title: title)
                        if !notes.isEmpty {
                            todoStore.setNotes(item.id, notes: notes)
                        }
                        if let date {
                            todoStore.setPlannedAt(item.id, date: date)
                        }
                        newTitle = ""
                        activeSheet = nil
                    },
                    onCancel: { activeSheet = nil }
                )
            }
        }
        .alert(
            "删除任务",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )
        ) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let todo = pendingDelete {
                    todoStore.remove(todo.id)
                }
                pendingDelete = nil
            }
        } message: {
            Text("确定删除「\(pendingDelete?.title ?? "")」吗？\n删除后不可恢复。")
        }
    }

    private var activeTodos: [Todo] {
        todoStore.active
    }

    private var todoItems: [Todo] {
        activeTodos.filter { $0.status == TodoStatus.todo }
    }

    private var doingItems: [Todo] {
        activeTodos.filter { $0.status == TodoStatus.doing }
    }

    private var doneItems: [Todo] {
        activeTodos.filter { $0.status == TodoStatus.done }
    }

    private var terminatedItems: [Todo] {
        activeTodos.filter { $0.status == TodoStatus.terminated }
    }

    private var overdueCount: Int {
        activeTodos.filter { todoStore.isOverdue($0) }.count
    }

    private var header: some View {
        HStack {
            Text("任务")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(TNColor.textPrimary)
            Spacer()
            Button {
                Task { @MainActor in
                    await sync.request(.todos)
                }
            } label: {
                SpinningIcon(
                    systemName: "arrow.triangle.2.circlepath",
                    spinning: sync.status.isSyncing,
                    color: sync.status.isSyncing ? TNColor.green : TNColor.textPrimary,
                    size: 19
                )
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("同步任务")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    private var statsRow: some View {
        HStack(spacing: 8) {
            Text(statsText)
                .font(.system(size: 12))
                .foregroundStyle(TNColor.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
            Spacer(minLength: 4)
            Text(
                sync.status.lastSyncDate == nil
                    ? "尚未同步"
                    : "上次同步 \(TNDateFormat.shortTime(sync.status.lastSyncDate))"
            )
                .font(.system(size: 10))
                .foregroundStyle(TNColor.textQuaternary)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var statsText: String {
        var text = "待完成 \(todoItems.count) · 进行中 \(doingItems.count) · 已完成 \(doneItems.count)"
        if !terminatedItems.isEmpty {
            text += " · 终止 \(terminatedItems.count)"
        }
        if overdueCount > 0 {
            text += " · 逾期 \(overdueCount)"
        }
        return text
    }

    private var filterRow: some View {
        HStack(spacing: 6) {
            ForEach(TodoFilter.allCases, id: \.self) { item in
                let selected = filter == item
                Button {
                    filter = item
                } label: {
                    Text(item.label)
                        .font(.system(size: 12))
                        .foregroundStyle(selected ? Color.white : TNColor.textSecondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 5)
                        .background(selected ? TNColor.green : TNColor.inputBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var todoList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                group(
                    title: "待完成",
                    items: todoItems,
                    color: TNColor.red,
                    isDoneGroup: false
                )
                group(
                    title: "进行中",
                    items: doingItems,
                    color: TNColor.amber,
                    isDoneGroup: false
                )
                if filter == .all {
                    group(
                        title: "已完成",
                        items: doneItems,
                        color: TNColor.green,
                        isDoneGroup: true
                    )
                    group(
                        title: "已终止",
                        items: terminatedItems,
                        color: TNColor.textQuaternary,
                        isDoneGroup: true
                    )
                }
                if activeTodos.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 28))
                            .foregroundStyle(TNColor.textQuaternary)
                        Text("还没有任务，先添加一条吧")
                            .font(.system(size: 13))
                            .foregroundStyle(TNColor.textTertiary)
                    }
                    .padding(.top, 48)
                }
                Spacer().frame(height: 8)
            }
            .padding(.horizontal, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func group(
        title: String,
        items: [Todo],
        color: Color,
        isDoneGroup: Bool
    ) -> some View {
        if !items.isEmpty {
            HStack(spacing: 8) {
                ZStack {
                    Circle().fill(color.opacity(0.13))
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)
                }
                .frame(width: 20, height: 20)
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(TNColor.textSecondary)
                Text("\(items.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(TNColor.textQuaternary)
                Spacer()
            }
            .padding(.vertical, 8)

            ForEach(items) { todo in
                TodoRow(
                    todo: todo,
                    isDoneGroup: isDoneGroup,
                    isOverdue: todoStore.isOverdue(todo),
                    onEdit: { activeSheet = .edit(todo) },
                    onToggle: { todoStore.toggleDone(todo.id) },
                    onStart: { todoStore.setStatus(todo.id, status: TodoStatus.doing) },
                    onComplete: { todoStore.setStatus(todo.id, status: TodoStatus.done) },
                    onTerminate: { todoStore.setStatus(todo.id, status: TodoStatus.terminated) },
                    onRestore: { todoStore.setStatus(todo.id, status: TodoStatus.todo) },
                    onDelete: { pendingDelete = todo }
                )
            }
        }
    }

    private var quickAddBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(TNColor.green)
                TextField("添加任务，回车确认", text: $newTitle)
                    .font(.system(size: 13))
                    .submitLabel(.done)
                    .onSubmit(submitQuick)
                Button {
                    activeSheet = .create(newTitle)
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 15))
                        .foregroundStyle(TNColor.textTertiary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("详细添加")
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(TNColor.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button("添加", action: submitQuick)
                .buttonStyle(
                    TNPillButtonStyle(
                        background: TNColor.green,
                        foreground: .white,
                        radius: 9
                    )
                )
                .frame(height: 36)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(TNColor.background)
    }

    private func submitQuick() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        todoStore.add(title: title)
        newTitle = ""
    }

    private func isReadOnly(_ todo: Todo) -> Bool {
        todo.status == TodoStatus.done || todo.status == TodoStatus.terminated
    }
}

private struct TodoRow: View {
    let todo: Todo
    let isDoneGroup: Bool
    let isOverdue: Bool
    let onEdit: () -> Void
    let onToggle: () -> Void
    let onStart: () -> Void
    let onComplete: () -> Void
    let onTerminate: () -> Void
    let onRestore: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: onToggle) {
                StatusRingView(status: todo.status)
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换完成状态")

            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(todo.title)
                        .font(.system(size: 13))
                        .foregroundStyle(isDoneGroup ? TNColor.textQuaternary : TNColor.textPrimary)
                        .strikethrough(isDoneGroup)
                        .multilineTextAlignment(.leading)
                    let snippet = notesSnippet
                    if !snippet.isEmpty {
                        Text(snippet)
                            .font(.system(size: 11))
                            .foregroundStyle(TNColor.textTertiary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    if todo.plannedAt != nil {
                        Text(
                            TNDateFormat.displayPlannedDate(todo.plannedAt)
                                + (isOverdue ? " · 逾期" : "")
                        )
                        .font(.system(size: 10, weight: isOverdue ? .semibold : .regular))
                        .foregroundStyle(isOverdue ? TNColor.red : TNColor.textTertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(isOverdue ? Color.white : TNColor.inputBackground)
                        .clipShape(Capsule())
                    }
                }
                .padding(.leading, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 4) {
                switch todo.status {
                case TodoStatus.todo:
                    TodoActionChip(
                        label: "开始",
                        background: TNColor.greenTint,
                        foreground: TNColor.greenHover,
                        action: onStart
                    )
                    TodoActionChip(
                        label: "终止",
                        background: TNColor.background,
                        foreground: TNColor.textTertiary,
                        bordered: true,
                        action: onTerminate
                    )
                case TodoStatus.doing:
                    TodoActionChip(
                        label: "完成",
                        background: TNColor.amberTint,
                        foreground: Color(hex: 0xB9770A),
                        action: onComplete
                    )
                    TodoActionChip(
                        label: "终止",
                        background: TNColor.background,
                        foreground: TNColor.textTertiary,
                        bordered: true,
                        action: onTerminate
                    )
                case TodoStatus.terminated:
                    TodoActionChip(
                        label: "恢复",
                        background: TNColor.inputBackground,
                        foreground: TNColor.textTertiary,
                        action: onRestore
                    )
                default:
                    EmptyView()
                }

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 14))
                        .foregroundStyle(TNColor.textQuaternary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除任务")
            }
            .padding(.top, 1)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 11)
        .background(isOverdue ? TNColor.redTint : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(isOverdue ? TNColor.redLine : Color.clear, lineWidth: 0.75)
        )
        .padding(.vertical, 4)
    }

    private var notesSnippet: String {
        let text = RichTextHTMLCodec.visibleText(todo.notes)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if ImagePathScanner.attachmentPaths(todo.notes).isEmpty {
            return text
        }
        return text + "[图片]"
    }
}

private struct TodoActionChip: View {
    let label: String
    let background: Color
    let foreground: Color
    var bordered = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(foreground)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(background)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(bordered ? TNColor.line : Color.clear, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
