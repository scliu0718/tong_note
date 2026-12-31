import Foundation
import SwiftUI

private enum NoteSort: String, CaseIterable {
    case updated
    case created
    case title

    var label: String {
        switch self {
        case .updated: return "最近更新"
        case .created: return "按创建"
        case .title: return "按标题"
        }
    }
}

struct NotesView: View {
    @EnvironmentObject private var notesStore: NoteStore
    @EnvironmentObject private var todoStore: TodoStore
    @EnvironmentObject private var avatarStore: AvatarStore
    @EnvironmentObject private var notebookStore: NotebookStore
    @EnvironmentObject private var auth: AuthState

    let onOpenNote: (String) -> Void
    let onOpenTodo: () -> Void
    let onOpenMe: () -> Void

    @State private var selectedNotebook = Notebooks.all
    @State private var selectedTag: String?
    @State private var query = ""
    @State private var sort: NoteSort = .updated
    @State private var showNewNotebook = false
    @State private var pendingDeleteNotebook: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            TopBarDivider()
            notebookChips
            tagChips
            searchBar
            sortBar
            TopBarDivider()
            noteList
        }
        .background(TNColor.background.ignoresSafeArea())
        .sheet(isPresented: $showNewNotebook) {
            NewNotebookSheet { created in
                selectedNotebook = created
                selectedTag = nil
            }
            .presentationDetents([.height(270)])
            .presentationDragIndicator(.hidden)
        }
        .alert(
            "删除笔记本「\(pendingDeleteNotebook ?? "")」？",
            isPresented: Binding(
                get: { pendingDeleteNotebook != nil },
                set: { if !$0 { pendingDeleteNotebook = nil } }
            )
        ) {
            Button("取消", role: .cancel) {
                pendingDeleteNotebook = nil
            }
            Button("删除", role: .destructive) {
                confirmDeleteNotebook()
            }
        } message: {
            Text(deleteNotebookMessage)
        }
        .onChange(of: tagCounts) { _, counts in
            if let tag = selectedTag, counts[tag] == nil {
                selectedTag = nil
            }
        }
        .onChange(of: notebookStore.all) { _, all in
            if !all.contains(selectedNotebook) {
                selectedNotebook = Notebooks.all
            }
        }
    }

    private var accountName: String {
        guard let name = auth.account?.displayName, !name.isEmpty else {
            return "获取中…"
        }
        return name
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: onOpenMe) {
                AvatarGlyphView(preset: avatarStore.current(), size: 30)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text("笔记")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(TNColor.textPrimary)
                Text("当前百度账号：\(accountName)")
                    .font(.system(size: 10))
                    .foregroundStyle(TNColor.textTertiary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                searchFocused = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(TNColor.textPrimary)
                    .frame(width: 38, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    private var notebookChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(notebookStore.all, id: \.self) { notebook in
                    let selected = selectedTag == nil && selectedNotebook == notebook
                    let deletable = notebookStore.customNotebooks.contains(notebook)
                    Button {
                        selectedNotebook = notebook
                        selectedTag = nil
                    } label: {
                        Text(notebook)
                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.white : TNColor.textSecondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .background(selected ? TNColor.green : TNColor.inputBackground)
                            .clipShape(Capsule())
                            .fixedSize()
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if deletable {
                            Button(role: .destructive) {
                                pendingDeleteNotebook = notebook
                            } label: {
                                Label("删除笔记本", systemImage: "trash")
                            }
                        }
                    }
                }

                Button {
                    showNewNotebook = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(TNColor.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(TNColor.inputBackground)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新建笔记本")
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 4)
    }

    private var tagCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for note in notesStore.notes where
            !note.purged
                && !note.isTrashed
                && note.id.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) != .orderedSame {
            for tag in note.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts
    }

    @ViewBuilder
    private var tagChips: some View {
        let tags = tagCounts.keys.sorted()
        if !tags.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        let selected = selectedTag == tag
                        Button {
                            if selected {
                                selectedTag = nil
                            } else {
                                selectedTag = tag
                                selectedNotebook = Notebooks.all
                            }
                        } label: {
                            Text("# \(tag)")
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color.white : TNColor.baiduDeep)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(selected ? TNColor.baiduBlue : TNColor.baiduTint)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.top, 8)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(TNColor.textQuaternary)
            TextField("搜索笔记、标签…", text: $query)
                .font(.system(size: 13))
                .foregroundStyle(TNColor.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($searchFocused)
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(TNColor.textQuaternary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(TNColor.inputBackground)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var sortBar: some View {
        HStack(spacing: 14) {
            ForEach(NoteSort.allCases, id: \.self) { item in
                Button {
                    sort = item
                } label: {
                    Text(item.label)
                        .font(.system(size: 12, weight: sort == item ? .semibold : .regular))
                        .foregroundStyle(sort == item ? TNColor.green : TNColor.textTertiary)
                        .padding(.bottom, 6)
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
    }

    private var filteredNotes: [Note] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = notesStore.notes.filter { note in
            guard !note.purged, !note.isTrashed,
                  note.id.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) != .orderedSame else {
                return false
            }
            if selectedNotebook != Notebooks.all && note.notebook != selectedNotebook {
                return false
            }
            if let selectedTag, !note.tags.contains(selectedTag) {
                return false
            }
            if !trimmed.isEmpty {
                let matches = note.title.localizedCaseInsensitiveContains(trimmed)
                    || note.plainBody.localizedCaseInsensitiveContains(trimmed)
                    || note.tags.contains(where: {
                        $0.localizedCaseInsensitiveContains(trimmed)
                    })
                if !matches { return false }
            }
            return true
        }

        return base.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            switch sort {
            case .updated:
                return timestamp(lhs.updatedAt) > timestamp(rhs.updatedAt)
            case .created:
                return timestamp(lhs.createdAt) > timestamp(rhs.createdAt)
            case .title:
                return lhs.title.localizedCompare(rhs.title) == .orderedAscending
            }
        }
    }

    private var noteList: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    HStack(spacing: 10) {
                        QuickCard(
                            icon: "arrow.left.arrow.right",
                            tint: TNColor.green,
                            background: TNColor.greenTint,
                            title: "快同步",
                            subtitle: "多设备共享",
                            badge: 0
                        ) {
                            onOpenNote(QUICK_SYNC_NOTE_ID)
                        }
                        QuickCard(
                            icon: "checkmark",
                            tint: TNColor.amber,
                            background: TNColor.amberTint,
                            title: "快任务",
                            subtitle: "待完成 · 进行中",
                            badge: todoStore.overdueCount
                        ) {
                            onOpenTodo()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    if filteredNotes.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 28))
                                .foregroundStyle(TNColor.textQuaternary)
                            Text(trimmedQueryEmpty ? "还没有笔记，点右下角开始记录" : "没有找到匹配的笔记")
                                .font(.system(size: 13))
                                .foregroundStyle(TNColor.textTertiary)
                        }
                        .padding(.top, 48)
                    } else {
                        ForEach(filteredNotes) { note in
                            NoteRow(note: note) {
                                onOpenNote(note.id)
                            }
                            .contextMenu {
                                Button {
                                    notesStore.togglePin(note.id)
                                } label: {
                                    Label(note.pinned ? "取消置顶" : "置顶笔记", systemImage: "pin")
                                }
                                Button(role: .destructive) {
                                    notesStore.moveToTrash(note.id)
                                } label: {
                                    Label("移入回收站", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 86)
            }
            .scrollDismissesKeyboard(.interactively)

            Button {
                let note = notesStore.addNote(notebook: selectedNotebook)
                onOpenNote(note.id)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(TNColor.green)
                    .clipShape(Circle())
                    .shadow(color: Color.black.opacity(0.16), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("新建笔记")
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var trimmedQueryEmpty: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var deleteNotebookMessage: String {
        guard let name = pendingDeleteNotebook else { return "" }
        let count = notesStore.notes.filter {
            !$0.purged
                && !$0.isTrashed
                && $0.id.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) != .orderedSame
                && $0.notebook == name
        }.count
        if count > 0 {
            return "该笔记本下有 \(count) 篇笔记，删除后会自动转移到「全部笔记」，笔记本身不会丢失。"
        }
        return "该笔记本下暂无笔记，删除后会从笔记本列表中移除。"
    }

    private func confirmDeleteNotebook() {
        guard let name = pendingDeleteNotebook else { return }
        notesStore.moveNotes(fromNotebook: name, toNotebook: Notebooks.all)
        notebookStore.remove(name)
        if selectedNotebook == name {
            selectedNotebook = Notebooks.all
        }
        pendingDeleteNotebook = nil
    }

    private func timestamp(_ iso: String) -> TimeInterval {
        ISO8601.date(from: iso)?.timeIntervalSince1970 ?? 0
    }
}

private struct QuickCard: View {
    let icon: String
    let tint: Color
    let background: Color
    let title: String
    let subtitle: String
    let badge: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(background)
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(tint)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(TNColor.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(TNColor.textQuaternary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    OverdueCountBadge(count: badge)
                        .padding(.top, 7)
                        .padding(.trailing, 9)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

private struct NoteRow: View {
    let note: Note
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    if note.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(TNColor.amber)
                    }
                    Text(note.title.isEmpty ? "无标题" : note.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(TNColor.textPrimary)
                        .lineLimit(1)
                }
                Text(note.snippet)
                    .font(.system(size: 12))
                    .foregroundStyle(TNColor.textTertiary)
                    .lineLimit(2)
                    .lineSpacing(3)
                    .padding(.top, 4)
                HStack(spacing: 6) {
                    Text(TNDateFormat.displayTime(note.updatedAt))
                        .font(.system(size: 11))
                        .foregroundStyle(TNColor.textQuaternary)
                    ForEach(note.tags.prefix(2), id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 10))
                            .foregroundStyle(TNColor.textTertiary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color(hex: 0xEFEFF1))
                            .clipShape(Capsule())
                    }
                    Spacer()
                }
                .padding(.top, 8)
                TopBarDivider()
                    .padding(.top, 13)
            }
            .padding(.horizontal, 16)
            .padding(.top, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct NewNotebookSheet: View {
    @EnvironmentObject private var notebookStore: NotebookStore
    @Environment(\.dismiss) private var dismiss
    let onCreated: (String) -> Void

    @State private var name = ""
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "新建笔记本")
            VStack(alignment: .leading, spacing: 8) {
                TextField("笔记本名称（最多 12 个字）", text: $name)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(TNColor.inputBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .onChange(of: name) { _, _ in errorMessage = nil }

                Text(
                    errorMessage
                        ?? "新笔记本会出现在笔记本列表中，编辑笔记时也能把笔记切换过去。"
                )
                .font(.system(size: 11))
                .foregroundStyle(errorMessage == nil ? TNColor.textTertiary : TNColor.red)
                .lineSpacing(3)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            TopBarDivider()
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .font(.system(size: 14))
                    .foregroundStyle(TNColor.textSecondary)
                Button("创建", action: submit)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(TNColor.green)
                    .padding(.leading, 18)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Spacer(minLength: 0)
        }
        .background(Color.white)
        .onAppear { focused = true }
    }

    private func submit() {
        switch notebookStore.add(name) {
        case .success:
            let created = name.trimmingCharacters(in: .whitespacesAndNewlines)
            onCreated(created)
            dismiss()
        case .failure(let error):
            errorMessage = error.errorDescription
        }
    }
}
