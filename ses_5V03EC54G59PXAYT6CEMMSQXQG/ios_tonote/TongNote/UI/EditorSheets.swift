import Foundation
import SwiftUI

enum EditorSheet: String, Identifiable {
    case more
    case title
    case tag
    case link
    case table
    case textColor
    case highlight

    var id: String { rawValue }
}

struct EditorMoreSheet: View {
    let onEditTitle: () -> Void
    let onAddTag: () -> Void
    let onSync: () -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "更多操作")
            actionRow("编辑标题", systemImage: "pencil", action: onEditTitle)
            rowDivider
            actionRow("添加标签", systemImage: "number", action: onAddTag)
            rowDivider
            actionRow("同步本篇", systemImage: "arrow.triangle.2.circlepath", action: onSync)
            rowDivider
            actionRow(
                "删除笔记（移入回收站）",
                systemImage: "trash",
                color: TNColor.red,
                action: onDelete
            )
            cancelButton(action: onCancel)
        }
        .background(Color.white)
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.hidden)
    }

    private var rowDivider: some View {
        TopBarDivider()
            .padding(.horizontal, 32)
    }

    private func actionRow(
        _ title: String,
        systemImage: String,
        color: Color = TNColor.textPrimary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 14))
                Spacer()
            }
            .foregroundStyle(color)
            .padding(.horizontal, 24)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cancelButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("取消")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(TNColor.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Color(hex: 0xF2F2F5))
                .clipShape(Capsule())
                .padding(.horizontal, 48)
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }
}

struct TitleEditSheet: View {
    let initialTitle: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var draft: String
    @FocusState private var focused: Bool

    init(initialTitle: String, onSave: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.initialTitle = initialTitle
        self.onSave = onSave
        self.onCancel = onCancel
        _draft = State(initialValue: initialTitle)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "编辑标题")
            TextField("笔记标题", text: $draft)
                .font(.system(size: 14))
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .background(TNColor.inputBackground)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .focused($focused)
                .submitLabel(.done)
                .onSubmit {
                    onSave(draft.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                .padding(16)
            TopBarDivider()
            sheetButtons(confirmLabel: "保存") {
                onSave(draft.trimmingCharacters(in: .whitespacesAndNewlines))
            } onCancel: {
                onCancel()
            }
        }
        .background(Color.white)
        .presentationDetents([.height(210)])
        .onAppear { focused = true }
    }
}

struct TagEditSheet: View {
    let currentTags: [String]
    let suggestions: [String]
    let onAdd: (String) -> Void
    let onCancel: () -> Void

    @State private var draft = ""
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "添加标签")
            VStack(alignment: .leading, spacing: 8) {
                TextField("标签名称", text: $draft)
                    .font(.system(size: 14))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .background(TNColor.inputBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(commit)
                    .onChange(of: draft) { _, _ in errorMessage = nil }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(TNColor.red)
                }
                if !suggestions.isEmpty {
                    Text("已有标签")
                        .font(.system(size: 11))
                        .foregroundStyle(TNColor.textTertiary)
                        .padding(.top, 4)
                    FlowLayout(spacing: 6) {
                        ForEach(suggestions, id: \.self) { tag in
                            Button {
                                draft = tag
                                errorMessage = nil
                            } label: {
                                Text("# \(tag)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(TNColor.baiduDeep)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(TNColor.baiduTint)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Spacer(minLength: 0)
            TopBarDivider()
            sheetButtons(confirmLabel: "添加", onConfirm: commit, onCancel: onCancel)
        }
        .background(Color.white)
        .presentationDetents([.medium])
        .onAppear { focused = true }
    }

    private func commit() {
        let tag = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if tag.isEmpty {
            errorMessage = "标签不能为空"
        } else if currentTags.contains(tag) {
            errorMessage = "这篇笔记已有该标签"
        } else {
            onAdd(tag)
        }
    }
}

struct LinkEditSheet: View {
    let onConfirm: (String) -> Void
    let onCancel: () -> Void

    @State private var url = "https://"
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "插入链接")
            TextField("链接地址", text: $url)
                .font(.system(size: 14))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .background(TNColor.inputBackground)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .focused($focused)
                .padding(16)
            TopBarDivider()
            sheetButtons(confirmLabel: "确定") {
                let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { onConfirm(trimmed) }
            } onCancel: {
                onCancel()
            }
        }
        .background(Color.white)
        .presentationDetents([.height(210)])
        .onAppear { focused = true }
    }
}

struct TableInsertSheet: View {
    let onInsert: (Int, Int) -> Void
    let onCancel: () -> Void

    @State private var rows = 3
    @State private var columns = 3

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "插入表格")
            VStack(spacing: 14) {
                stepperRow(title: "行", value: $rows)
                stepperRow(title: "列", value: $columns)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
            Spacer(minLength: 0)
            TopBarDivider()
            sheetButtons(confirmLabel: "插入") {
                onInsert(rows, columns)
            } onCancel: {
                onCancel()
            }
        }
        .background(Color.white)
        .presentationDetents([.height(260)])
    }

    private func stepperRow(title: String, value: Binding<Int>) -> some View {
        HStack(spacing: 14) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(TNColor.textSecondary)
                .frame(width: 28, alignment: .leading)
            Button {
                value.wrappedValue = max(1, value.wrappedValue - 1)
            } label: {
                Text("−")
                    .font(.system(size: 18))
                    .frame(width: 32, height: 32)
                    .background(TNColor.inputBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(value.wrappedValue <= 1)

            Text("\(value.wrappedValue)")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 52)

            Button {
                value.wrappedValue = min(10, value.wrappedValue + 1)
            } label: {
                Text("+")
                    .font(.system(size: 18))
                    .frame(width: 32, height: 32)
                    .background(TNColor.inputBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(value.wrappedValue >= 10)
        }
    }
}

struct ColorPickerSheet: View {
    let title: String
    let colors: [String]
    let onSelect: (String) -> Void
    let onCancel: () -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 44), spacing: 12)
    ]

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: title)
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(colors, id: \.self) { hex in
                    Button {
                        onSelect(hex)
                    } label: {
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(hexString: hex))
                                .frame(height: 34)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(TNColor.line, lineWidth: 0.75)
                                )
                            Text(hex.uppercased())
                                .font(.system(size: 8))
                                .foregroundStyle(TNColor.textTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            Spacer(minLength: 0)
            TopBarDivider()
            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .font(.system(size: 14))
                    .foregroundStyle(TNColor.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color.white)
        .presentationDetents([.height(390)])
    }
}

@ViewBuilder
func editorSheetButtons(
    confirmLabel: String,
    onConfirm: @escaping () -> Void,
    onCancel: @escaping () -> Void
) -> some View {
    HStack {
        Spacer()
        Button("取消", action: onCancel)
            .font(.system(size: 14))
            .foregroundStyle(TNColor.textSecondary)
        Button(confirmLabel, action: onConfirm)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(TNColor.greenHover)
            .padding(.leading, 18)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
}

private extension TitleEditSheet {
    func sheetButtons(
        confirmLabel: String,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) -> some View {
        editorSheetButtons(
            confirmLabel: confirmLabel,
            onConfirm: onConfirm,
            onCancel: onCancel
        )
    }
}

private extension TagEditSheet {
    func sheetButtons(
        confirmLabel: String,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) -> some View {
        editorSheetButtons(
            confirmLabel: confirmLabel,
            onConfirm: onConfirm,
            onCancel: onCancel
        )
    }
}

private extension LinkEditSheet {
    func sheetButtons(
        confirmLabel: String,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) -> some View {
        editorSheetButtons(
            confirmLabel: confirmLabel,
            onConfirm: onConfirm,
            onCancel: onCancel
        )
    }
}

private extension TableInsertSheet {
    func sheetButtons(
        confirmLabel: String,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) -> some View {
        editorSheetButtons(
            confirmLabel: confirmLabel,
            onConfirm: onConfirm,
            onCancel: onCancel
        )
    }
}
