import Foundation
import PhotosUI
import SwiftUI

struct EditorView: View {
    @EnvironmentObject private var notesStore: NoteStore
    @EnvironmentObject private var cursors: SyncCursorStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    let noteID: String

    @StateObject private var editorController = RichTextEditorController()
    @State private var title = ""
    @State private var htmlForEditor = ""
    @State private var editable = false
    @State private var reloadToken = 0
    @State private var edited = false
    @State private var saving = false
    @State private var activeSheet: EditorSheet?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var errorMessage: String?
    @State private var loadedBody: String?
    @State private var loadedFormat: String?

    private let textColors = [
        "#1D1D1F", "#E5484D", "#F59E42", "#F7CE46", "#35A45A",
        "#2F7BEE", "#C86DD7", "#86868B", "#1A9E5C"
    ]
    private let highlightColors = [
        "#FCEFB4", "#DCEFD8", "#D6EFF0", "#D9E6F8", "#FBE4D6",
        "#F2F2F4", "#F7CE46", "#35A45A", "#FFFFFF"
    ]

    var body: some View {
        Group {
            if let note = notesStore.note(id: noteID) {
                editorContent(note)
            } else {
                Color.white
                    .onAppear { dismiss() }
            }
        }
        .background(Color.white.ignoresSafeArea())
        .sheet(item: $activeSheet) { sheet in
            sheetContent(sheet)
        }
        .alert(
            "图片导入失败",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "请换一张图片重试")
        }
        .onAppear {
            loadInitialIfNeeded()
        }
        .task(id: "open-\(noteID)") {
            await pullOnOpen()
        }
        .task(id: "autosave-\(noteID)") {
            await autoSaveLoop()
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task { @MainActor in
                await handlePickedPhoto(item)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background, edited else { return }
            Task { @MainActor in
                if await saveBody() {
                    edited = false
                    sync.flushNotesSoon()
                }
            }
        }
    }

    private var needSave: Bool {
        _ = cursors.dirtyCount
        return edited || cursors.isDirty(noteID, isTodo: false)
    }

    private var currentNoteTags: [String] {
        notesStore.note(id: noteID)?.tags ?? []
    }

    private var tagSuggestions: [String] {
        notesStore.allTags.filter { !currentNoteTags.contains($0) }
    }

    @ViewBuilder
    private func editorContent(_ note: Note) -> some View {
        let readOnly = note.contentFormat != NoteContentFormat.richText
        let saveNeeded = needSave
        let syncing = sync.status.isSyncing || saving

        VStack(spacing: 0) {
            header(saveNeeded: saveNeeded, syncing: syncing)
            TopBarDivider()
            metaRow(note)
            if readOnly {
                Text("此笔记为 Markdown 格式，手机端暂不支持编辑，请在电脑端修改")
                    .font(.system(size: 12))
                    .foregroundStyle(TNColor.baiduDeep)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(TNColor.baiduTint)
            } else {
                formatBar
                TopBarDivider()
            }

            RichTextWebView(
                html: htmlForEditor,
                editable: editable,
                reloadToken: reloadToken,
                rootURL: TongStorage.shared.attachmentsURL,
                htmlFileURL: TongStorage.shared.editorHTMLFile,
                controller: editorController,
                onEdited: {
                    if !edited {
                        edited = true
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func header(saveNeeded: Bool, syncing: Bool) -> some View {
        HStack(spacing: 0) {
            BackCircleButton {
                Task { @MainActor in
                    await leave()
                }
            }

            Text(title.isEmpty ? "无标题" : title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(title.isEmpty ? TNColor.textQuaternary : TNColor.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Task { @MainActor in
                    if saveNeeded {
                        await saveAndSync()
                    } else {
                        await pullFromCloud()
                    }
                }
            } label: {
                SpinningIcon(
                    systemName: saveNeeded && !syncing
                        ? "square.and.arrow.down"
                        : "arrow.triangle.2.circlepath",
                    spinning: syncing,
                    color: syncing || saveNeeded ? TNColor.green : TNColor.textPrimary,
                    size: 19
                )
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(syncing)
            .accessibilityLabel(syncing ? "同步中" : (saveNeeded ? "保存" : "同步本篇"))

            Button {
                activeSheet = .more
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(TNColor.textPrimary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("更多")
        }
        .padding(.leading, 2)
        .padding(.trailing, 2)
    }

    private func metaRow(_ note: Note) -> some View {
        let isQuick = note.id.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) == .orderedSame
        return FlowLayout(spacing: 6) {
            Text(isQuick ? "独立笔记" : note.notebook)
                .font(.system(size: 11))
                .foregroundStyle(TNColor.greenHover)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(TNColor.greenTint)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            ForEach(note.tags, id: \.self) { tag in
                Text("# \(tag)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(TNColor.baiduDeep)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .background(TNColor.baiduTint)
                    .clipShape(Capsule())
            }

            Text(
                note.contentFormat == NoteContentFormat.richText
                    ? "定时 / 返回自动同步"
                    : "Markdown 笔记 · 只读"
            )
            .font(.system(size: 10))
            .foregroundStyle(TNColor.textTertiary)
            .padding(.leading, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    private var formatBar: some View {
        FlowLayout(spacing: 3) {
            FmtTextChip(label: "正文") {
                Task { @MainActor in await exec("formatBlock", value: "p") }
            }
            FmtTextChip(label: "H1") {
                Task { @MainActor in await exec("formatBlock", value: "h1") }
            }
            FmtTextChip(label: "H2") {
                Task { @MainActor in await exec("formatBlock", value: "h2") }
            }
            FmtTextChip(label: "H3") {
                Task { @MainActor in await exec("formatBlock", value: "h3") }
            }
            FmtSeparator()
            FmtIconButton(systemName: "text.quote", label: "引用") {
                Task { @MainActor in await blockToggle("blockquote") }
            }
            FmtIconButton(
                systemName: "chevron.left.forwardslash.chevron.right",
                label: "代码块"
            ) {
                Task { @MainActor in await blockToggle("pre") }
            }
            FmtIconButton(systemName: "list.bullet", label: "无序列表") {
                Task { @MainActor in await listCycle("ul") }
            }
            FmtIconButton(systemName: "list.number", label: "有序列表") {
                Task { @MainActor in await listCycle("ol") }
            }
            FmtSeparator()
            FmtIconButton(systemName: "bold", label: "加粗") {
                Task { @MainActor in await exec("bold") }
            }
            FmtIconButton(systemName: "italic", label: "斜体") {
                Task { @MainActor in await exec("italic") }
            }
            FmtIconButton(systemName: "underline", label: "下划线") {
                Task { @MainActor in await exec("underline") }
            }
            FmtIconButton(systemName: "strikethrough", label: "删除线") {
                Task { @MainActor in await exec("strikeThrough") }
            }
            FmtSeparator()
            FmtIconButton(systemName: "textformat", label: "文字颜色") {
                activeSheet = .textColor
            }
            FmtIconButton(systemName: "highlighter", label: "背景颜色") {
                activeSheet = .highlight
            }
            FmtSeparator()
            FmtIconButton(systemName: "link", label: "插入链接") {
                activeSheet = .link
            }
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                formatIconLabel(systemName: "photo")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("插入图片")
            FmtIconButton(systemName: "tablecells", label: "插入表格") {
                activeSheet = .table
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(TNColor.subtleBackground)
    }

    private func formatIconLabel(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(TNColor.textSecondary)
            .frame(width: 30, height: 26)
            .background(Color(hex: 0xF4F4F6))
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    // MARK: - 生命周期与同步

    private func loadInitialIfNeeded() {
        guard loadedBody == nil, let note = notesStore.note(id: noteID) else { return }
        title = note.title
        loadedBody = note.body
        loadedFormat = note.contentFormat
        editable = note.contentFormat == NoteContentFormat.richText
        htmlForEditor = note.contentFormat == NoteContentFormat.richText
            ? note.body
            : MarkdownConverter.toHTML(note.body)
        reloadToken += 1
    }

    private func pullOnOpen() async {
        loadInitialIfNeeded()
        await sync.request(.oneNote(noteID))
        var waited = 0
        while sync.status.isSyncing && waited < 60 {
            try? await Task.sleep(nanoseconds: 300_000_000)
            waited += 1
        }
        guard !edited, let latest = notesStore.note(id: noteID) else { return }
        if latest.body != loadedBody || latest.contentFormat != loadedFormat {
            applyRemote(latest)
        } else if latest.title != title {
            title = latest.title
        }
    }

    private func autoSaveLoop() async {
        let interval: TimeInterval = noteID.caseInsensitiveCompare(QUICK_SYNC_NOTE_ID) == .orderedSame
            ? SyncEngine.quickNoteUploadInterval
            : SyncEngine.notesUploadInterval
        while !Task.isCancelled {
            do {
                try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            } catch {
                return
            }
            if edited {
                let saved = await saveBody()
                if saved {
                    edited = false
                    await sync.flushNotes()
                }
            }
        }
    }

    private func applyRemote(_ note: Note) {
        title = note.title
        loadedBody = note.body
        loadedFormat = note.contentFormat
        editable = note.contentFormat == NoteContentFormat.richText
        htmlForEditor = note.contentFormat == NoteContentFormat.richText
            ? note.body
            : MarkdownConverter.toHTML(note.body)
        reloadToken += 1
        edited = false
    }

    private func saveBody() async -> Bool {
        guard let latest = notesStore.note(id: noteID),
              latest.contentFormat == NoteContentFormat.richText else {
            return false
        }
        guard let html = await editorController.captureBody() else { return false }
        applyCaptured(html)
        return true
    }

    private func applyCaptured(_ rawHTML: String) {
        var html = rawHTML
            .replacingOccurrences(of: "src=\"../attachments/", with: "src=\"attachments/")
            .replacingOccurrences(of: "src='../attachments/", with: "src='attachments/")
        let rootString = TongStorage.shared.rootURL.absoluteString
        let basePrefix = rootString.hasSuffix("/") ? rootString : rootString + "/"
        html = html.replacingOccurrences(of: basePrefix, with: "")
        notesStore.updateContent(noteID, body: html, format: NoteContentFormat.richText)
        loadedBody = html
        loadedFormat = NoteContentFormat.richText
        edited = false
    }

    private func saveAndSync() async {
        saving = true
        defer { saving = false }
        if edited {
            _ = await saveBody()
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        await sync.syncSingleNote(noteID)
        edited = false
    }

    private func pullFromCloud() async {
        if let remote = await sync.pullSingleNote(noteID) {
            applyRemote(remote)
        }
    }

    private func leave() async {
        if edited {
            _ = await saveBody()
        }
        sync.flushNotesSoon()
        dismiss()
    }

    // MARK: - 编辑器命令

    private func exec(_ command: String, value: String? = nil) async {
        guard notesStore.note(id: noteID)?.contentFormat == NoteContentFormat.richText else {
            return
        }
        let script: String
        if let value {
            script = "document.execCommand(\(jsQuote(command)), false, \(jsQuote(value)));"
        } else {
            script = "document.execCommand(\(jsQuote(command)));"
        }
        if let html = await editorController.captureBody(command: script) {
            applyCaptured(html)
        }
    }

    private func blockToggle(_ tag: String) async {
        guard notesStore.note(id: noteID)?.contentFormat == NoteContentFormat.richText else {
            return
        }
        let target = tag.uppercased()
        let script = """
        (function(){
          var target = \(jsQuote(target));
          var sel = window.getSelection();
          if(!sel || sel.rangeCount === 0) return document.body.innerHTML;
          var node = sel.anchorNode;
          if(node && node.nodeType === 3) node = node.parentNode;
          var blocks = [];
          while(node && node.nodeType !== 9){
            if(node.nodeType === 1 && node.tagName === target) blocks.push(node);
            node = node.parentNode;
          }
          if(blocks.length){
            blocks.forEach(function(b){
              var p = b.parentNode;
              if(!p) return;
              while(b.firstChild) p.insertBefore(b.firstChild, b);
              p.removeChild(b);
            });
          } else {
            document.execCommand('formatBlock', false, target.toLowerCase());
          }
          return document.body.innerHTML;
        })();
        """
        if let html = await editorController.captureBody(command: script) {
            applyCaptured(html)
        }
    }

    private func listCycle(_ tag: String) async {
        guard notesStore.note(id: noteID)?.contentFormat == NoteContentFormat.richText else {
            return
        }
        let upper = tag.uppercased()
        let command = tag == "ol" ? "insertOrderedList" : "insertUnorderedList"
        let script = """
        (function(){
          function findLi(n){
            while(n && n.nodeType !== 9){
              if(n.nodeType === 1 && n.tagName === 'LI') return n;
              n = n.parentNode;
            }
            return null;
          }
          var sel = window.getSelection();
          if(!sel || sel.rangeCount === 0) return document.body.innerHTML;
          var node = sel.anchorNode;
          if(node && node.nodeType === 3) node = node.parentNode;
          var li = findLi(node);
          if(!li){
            document.execCommand('\(command)');
          } else {
            var list = li.parentNode;
            var same = list && list.tagName === '\(upper)';
            if(!same){
              document.execCommand('\(command)');
            } else {
              var level = parseInt(li.getAttribute('data-level') || '0', 10);
              if(level < 1){
                li.setAttribute('data-level', String(level + 1));
              } else {
                li.removeAttribute('data-level');
                document.execCommand('\(command)');
              }
            }
          }
          return document.body.innerHTML;
        })();
        """
        if let html = await editorController.captureBody(command: script) {
            applyCaptured(html)
        }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        defer { pickedPhoto = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                errorMessage = "无法读取所选图片"
                return
            }
            guard let relativePath = AttachmentStore.shared.importImage(
                data: data,
                noteId: noteID
            ) else {
                errorMessage = "图片导入失败，请换一张重试"
                return
            }
            await exec("insertImage", value: "../" + relativePath)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func jsQuote(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
              let array = String(data: data, encoding: .utf8),
              array.count >= 2 else {
            return "\"\""
        }
        return String(array.dropFirst().dropLast())
    }

    // MARK: - 弹窗

    @ViewBuilder
    private func sheetContent(_ sheet: EditorSheet) -> some View {
        switch sheet {
        case .more:
            EditorMoreSheet(
                onEditTitle: { switchSheet(to: .title) },
                onAddTag: { switchSheet(to: .tag) },
                onSync: {
                    activeSheet = nil
                    Task { @MainActor in await sync.syncSingleNote(noteID) }
                },
                onDelete: {
                    activeSheet = nil
                    notesStore.moveToTrash(noteID)
                    dismiss()
                },
                onCancel: { activeSheet = nil }
            )
        case .title:
            TitleEditSheet(
                initialTitle: title,
                onSave: { newTitle in
                    title = newTitle
                    notesStore.updateTitle(noteID, title: newTitle)
                    activeSheet = nil
                },
                onCancel: { activeSheet = nil }
            )
        case .tag:
            TagEditSheet(
                currentTags: currentNoteTags,
                suggestions: tagSuggestions,
                onAdd: { tag in
                    notesStore.addTag(noteID, tag: tag)
                    activeSheet = nil
                },
                onCancel: { activeSheet = nil }
            )
        case .link:
            LinkEditSheet(
                onConfirm: { url in
                    activeSheet = nil
                    Task { @MainActor in await exec("createLink", value: url) }
                },
                onCancel: { activeSheet = nil }
            )
        case .table:
            TableInsertSheet(
                onInsert: { rows, columns in
                    activeSheet = nil
                    let table = RichTextTableCodec.makeTableHTML(
                        rows: rows,
                        columns: columns
                    )
                    Task { @MainActor in await exec("insertHTML", value: table) }
                },
                onCancel: { activeSheet = nil }
            )
        case .textColor:
            ColorPickerSheet(
                title: "文字颜色",
                colors: textColors,
                onSelect: { hex in
                    activeSheet = nil
                    Task { @MainActor in await exec("foreColor", value: hex) }
                },
                onCancel: { activeSheet = nil }
            )
        case .highlight:
            ColorPickerSheet(
                title: "背景颜色",
                colors: highlightColors,
                onSelect: { hex in
                    activeSheet = nil
                    Task { @MainActor in await exec("hiliteColor", value: hex) }
                },
                onCancel: { activeSheet = nil }
            )
        }
    }

    private func switchSheet(to target: EditorSheet) {
        activeSheet = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 320_000_000)
            activeSheet = target
        }
    }
}

private struct FmtTextChip: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(TNColor.textSecondary)
                .padding(.horizontal, 7)
                .frame(height: 26)
                .background(Color(hex: 0xF4F4F6))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct FmtIconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(TNColor.textSecondary)
                .frame(width: 30, height: 26)
                .background(Color(hex: 0xF4F4F6))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct FmtSeparator: View {
    var body: some View {
        Rectangle()
            .fill(TNColor.line)
            .frame(width: 1, height: 18)
            .padding(.horizontal, 4)
    }
}
