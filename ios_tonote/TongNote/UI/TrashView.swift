import Foundation
import SwiftUI

struct TrashView: View {
    @EnvironmentObject private var notesStore: NoteStore
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDelete: Note?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BackCircleButton { dismiss() }
                Text("回收站")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(TNColor.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            TopBarDivider()

            if notesStore.trashNotes.isEmpty {
                VStack {
                    Spacer()
                    Text("回收站是空的")
                        .font(.system(size: 13))
                        .foregroundStyle(TNColor.textQuaternary)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(notesStore.trashNotes) { note in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(note.title.isEmpty ? "无标题" : note.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(TNColor.textPrimary)
                                        .lineLimit(1)
                                    Text(
                                        "\(TNDateFormat.displayTime(note.deletedAt)) · 删除 30 天后将自动彻底删除"
                                    )
                                    .font(.system(size: 11))
                                    .foregroundStyle(TNColor.textQuaternary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                }
                                Spacer(minLength: 4)
                                Button("恢复") {
                                    notesStore.restore(note.id)
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(TNColor.green)
                                .buttonStyle(.plain)

                                Button("彻底删除") {
                                    pendingDelete = note
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(TNColor.red)
                                .buttonStyle(.plain)
                            }
                            .padding(14)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 20)
                }
            }
        }
        .background(TNColor.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            _ = notesStore.purgeExpiredTrash()
        }
        .alert(
            "彻底删除笔记？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )
        ) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let note = pendingDelete {
                    notesStore.permanentlyDelete(note.id)
                }
                pendingDelete = nil
            }
        } message: {
            Text("此操作不可恢复，笔记将被永久移除。")
        }
    }
}
