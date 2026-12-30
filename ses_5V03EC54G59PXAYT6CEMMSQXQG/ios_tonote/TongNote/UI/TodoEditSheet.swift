import Foundation
import PhotosUI
import SwiftUI
import UIKit

struct TodoEditSheet: View {
    let todoID: String?
    let initialTitle: String
    let initialNotes: String
    let initialDate: Date?
    let readOnly: Bool
    let confirmLabel: String
    let onSave: (String, String, Date?) -> Void
    let onCancel: () -> Void

    private let originalText: String
    private let originalImages: [String]
    private let originalNotes: String

    @State private var title: String
    @State private var notesText: String
    @State private var images: [String]
    @State private var plannedDate: Date?
    @State private var hasDate: Bool
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var previewImage: String?
    @State private var errorMessage: String?
    @State private var showDatePicker = false

    init(
        todoID: String?,
        initialTitle: String,
        initialNotes: String,
        initialDate: Date?,
        readOnly: Bool,
        confirmLabel: String,
        onSave: @escaping (String, String, Date?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.todoID = todoID
        self.initialTitle = initialTitle
        self.initialNotes = initialNotes
        self.initialDate = initialDate
        self.readOnly = readOnly
        self.confirmLabel = confirmLabel
        self.onSave = onSave
        self.onCancel = onCancel

        let plain = RichTextHTMLCodec.plainText(initialNotes)
        let foundImages = ImagePathScanner.attachmentPaths(initialNotes)
        originalText = plain
        originalImages = foundImages
        originalNotes = initialNotes
        _title = State(initialValue: initialTitle)
        _notesText = State(initialValue: plain)
        _images = State(initialValue: foundImages)
        _plannedDate = State(initialValue: initialDate)
        _hasDate = State(initialValue: initialDate != nil)
    }

    private var sheetTitle: String {
        if readOnly { return "查看任务" }
        return todoID == nil ? "新建任务" : "编辑任务"
    }

    private var canEditImages: Bool {
        !readOnly && todoID != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: sheetTitle)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if readOnly {
                        Text("只读 · 已完成 / 已终止的任务不可编辑")
                            .font(.system(size: 11))
                            .foregroundStyle(TNColor.textQuaternary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(hex: 0xF2F2F4))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }

                    Text("标题")
                        .font(.system(size: 12))
                        .foregroundStyle(TNColor.textSecondary)
                    TextField("任务标题", text: $title)
                        .font(.system(size: 14))
                        .disabled(readOnly)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(readOnly ? TNColor.subtleBackground : TNColor.inputBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .onChange(of: title) { _, _ in errorMessage = nil }

                    Text("备注")
                        .font(.system(size: 12))
                        .foregroundStyle(TNColor.textSecondary)
                        .padding(.top, 2)
                    TextField("备注", text: $notesText, axis: .vertical)
                        .font(.system(size: 14))
                        .lineLimit(2...7)
                        .disabled(readOnly)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(readOnly ? TNColor.subtleBackground : TNColor.inputBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                    if !images.isEmpty || canEditImages {
                        imagesSection
                    }

                    dateSection

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(TNColor.red)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }

            TopBarDivider()
            HStack {
                Spacer()
                if !readOnly {
                    Button(confirmLabel, action: submit)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(TNColor.greenHover)
                }
                Button(readOnly ? "关闭" : "取消", action: onCancel)
                    .font(.system(size: 14))
                    .foregroundStyle(TNColor.textSecondary)
                    .padding(.leading, 18)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color.white)
        .presentationDetents([.large])
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet(
                initialDate: plannedDate ?? Date(),
                onConfirm: { date in
                    plannedDate = date
                    hasDate = true
                    showDatePicker = false
                },
                onCancel: { showDatePicker = false }
            )
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { previewImage != nil },
                set: { if !$0 { previewImage = nil } }
            )
        ) {
            ImagePreviewView(relativePath: previewImage ?? "") {
                previewImage = nil
            }
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task { @MainActor in
                await handlePickedPhoto(item)
            }
        }
    }

    private var imagesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("图片")
                .font(.system(size: 12))
                .foregroundStyle(TNColor.textSecondary)
            FlowLayout(spacing: 8) {
                ForEach(images, id: \.self) { relativePath in
                    TodoImageThumbnail(
                        relativePath: relativePath,
                        showRemove: canEditImages,
                        onRemove: {
                            images.removeAll(where: { $0 == relativePath })
                        },
                        onTap: { previewImage = relativePath }
                    )
                }
                if canEditImages {
                    PhotosPicker(selection: $pickedPhoto, matching: .images) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(hex: 0xFBFBFB))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(TNColor.line, lineWidth: 1)
                                )
                            Image(systemName: "plus")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(TNColor.textTertiary)
                        }
                        .frame(width: 56, height: 56)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("添加图片")
                }
            }
        }
    }

    private var dateSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("计划日期")
                .font(.system(size: 12))
                .foregroundStyle(TNColor.textSecondary)
            HStack(spacing: 10) {
                Button {
                    if !readOnly {
                        showDatePicker = true
                    }
                } label: {
                    Text(hasDate ? TNDateFormat.dateOnly(plannedDate ?? Date()) : "未设置")
                        .font(.system(size: 12))
                        .foregroundStyle(hasDate ? TNColor.greenHover : TNColor.textTertiary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(hasDate ? TNColor.greenTint : TNColor.inputBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(readOnly)

                if hasDate && !readOnly {
                    Button("清除") {
                        plannedDate = nil
                        hasDate = false
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(TNColor.textTertiary)
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 2)
    }

    private func submit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "任务标题不能为空"
            return
        }
        let finalNotes: String
        if notesText == originalText && images == originalImages {
            finalNotes = originalNotes
        } else {
            finalNotes = notesToHTML(text: notesText, images: images)
        }
        onSave(trimmed, finalNotes, hasDate ? plannedDate : nil)
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        defer { pickedPhoto = nil }
        guard let todoID else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                errorMessage = "无法读取所选图片"
                return
            }
            guard let relativePath = AttachmentStore.shared.importImage(
                data: data,
                noteId: todoID
            ) else {
                errorMessage = "图片导入失败，请换一张重试"
                return
            }
            images.append(relativePath)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func notesToHTML(text: String, images: [String]) -> String {
        var html = ""
        let escaped = RichTextHTMLCodec.escapeText(text)
        for rawLine in escaped.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if !line.isEmpty {
                html += "<p>\(line)</p>"
            }
        }
        for image in images {
            html += "<p><img src=\"\(RichTextHTMLCodec.escapeAttribute(image))\"></p>"
        }
        return html
    }
}

private struct TodoImageThumbnail: View {
    let relativePath: String
    let showRemove: Bool
    let onRemove: () -> Void
    let onTap: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onTap) {
                ZStack {
                    Color(hex: 0xF7F7F9)
                    if let image = AttachmentStore.shared.image(
                        for: relativePath,
                        maxDimension: 240
                    ) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Text("无法加载")
                            .font(.system(size: 8))
                            .foregroundStyle(TNColor.textQuaternary)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)

            if showRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(Color.black.opacity(0.78))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
                .accessibilityLabel("删除图片")
            }
        }
    }
}

private struct DatePickerSheet: View {
    let onConfirm: (Date) -> Void
    let onCancel: () -> Void

    @State private var draft: Date

    init(
        initialDate: Date,
        onConfirm: @escaping (Date) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _draft = State(initialValue: initialDate)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "计划日期")
            DatePicker(
                "计划日期",
                selection: $draft,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .padding(.horizontal, 12)
            .padding(.top, 6)
            TopBarDivider()
            editorSheetButtons(
                confirmLabel: "确定",
                onConfirm: { onConfirm(draft) },
                onCancel: onCancel
            )
        }
        .background(Color.white)
        .presentationDetents([.height(500)])
    }
}

private struct ImagePreviewView: View {
    let relativePath: String
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.94)
                .ignoresSafeArea()
            if let image = AttachmentStore.shared.image(
                for: relativePath,
                maxDimension: 2048
            ) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(.horizontal, 12)
            } else {
                Text("图片无法加载")
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
    }
}
