import Foundation
import SwiftUI

struct SyncView: View {
    @EnvironmentObject private var auth: AuthState
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var cursors: SyncCursorStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("autoSyncEnabled") private var autoSyncEnabled = true

    var body: some View {
        VStack(spacing: 0) {
            header
            TopBarDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("笔记数据存放于你自己的百度网盘，同笔记仅做读写，不另建服务器。")
                        .font(.system(size: 12))
                        .foregroundStyle(TNColor.textTertiary)
                        .padding(.top, 8)

                    syncStatusCard
                    directoryCard
                    accountCard
                    Spacer().frame(height: 12)
                }
                .padding(.horizontal, 16)
            }
        }
        .background(TNColor.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(spacing: 0) {
            BackCircleButton { dismiss() }
            Text("同步与存储")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(TNColor.textPrimary)
            Spacer()
            Button {
                Task { @MainActor in
                    await sync.syncRound()
                }
            } label: {
                SpinningIcon(
                    systemName: cursors.dirtyCount > 0
                        ? "square.and.arrow.down"
                        : "arrow.triangle.2.circlepath",
                    spinning: sync.status.isSyncing,
                    color: cursors.dirtyCount > 0 ? TNColor.green : TNColor.textPrimary,
                    size: 19
                )
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(cursors.dirtyCount > 0 ? "保存并同步" : "同步")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
    }

    private var syncStatusCard: some View {
        SyncCard(title: "同步状态") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动同步")
                        .font(.system(size: 13))
                        .foregroundStyle(TNColor.textSecondary)
                    Text("联网时自动增量同步")
                        .font(.system(size: 10))
                        .foregroundStyle(TNColor.textQuaternary)
                }
                Spacer()
                Toggle("", isOn: $autoSyncEnabled)
                    .labelsHidden()
                    .tint(TNColor.green)
            }
            .padding(.vertical, 8)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("最近同步")
                        .font(.system(size: 13))
                        .foregroundStyle(TNColor.textSecondary)
                    Text(
                        sync.status.lastSyncDate == nil
                            ? "尚未同步"
                            : TNDateFormat.displayTime(sync.status.lastSyncDate)
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(TNColor.textQuaternary)
                }
                Spacer()
                Text(statusLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(statusColor)
            }
            .padding(.vertical, 8)

            HStack {
                Text("立即同步")
                    .font(.system(size: 13))
                    .foregroundStyle(TNColor.textSecondary)
                Spacer()
                Button {
                    Task { @MainActor in
                        await sync.syncRound()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                        Text(sync.status.isSyncing ? "同步中…" : "同步全部")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(TNColor.green)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(sync.status.isSyncing)
                .opacity(sync.status.isSyncing ? 0.7 : 1)
            }
            .padding(.vertical, 8)

            if sync.status.state == .failed, !sync.status.lastMessage.isEmpty {
                Text(sync.status.lastMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(TNColor.red)
                    .padding(.top, 2)
            }
        }
    }

    private var statusLabel: String {
        switch sync.status.state {
        case .success: return "已同步"
        case .syncing: return "同步中"
        case .failed: return "同步失败"
        case .idle: return "待同步"
        }
    }

    private var statusColor: Color {
        switch sync.status.state {
        case .success: return TNColor.green
        case .syncing: return TNColor.amber
        case .failed: return TNColor.red
        case .idle: return TNColor.textQuaternary
        }
    }

    private var directoryCard: some View {
        SyncCard(title: "云端目录结构") {
            VStack(alignment: .leading, spacing: 3) {
                Text("/apps/tong_log/")
                    .foregroundStyle(TNColor.baiduDeep)
                    .fontWeight(.semibold)
                Text("  ├─ notes/      每篇笔记一个 JSON")
                Text("  ├─ todos/      每条任务一个 JSON")
                Text("  ├─ attachments/  图片附件")
                Text("  ├─ notebooks.json")
                Text("  ├─ devices/     登录设备")
                Text("  └─ avatar.json")
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(TNColor.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
            .background(TNColor.subtleBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var accountCard: some View {
        SyncCard(title: "账号与安全") {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("当前百度账号")
                        .font(.system(size: 13))
                        .foregroundStyle(TNColor.textSecondary)
                    Text("百度网盘 OAuth 2.0 · 已授权")
                        .font(.system(size: 10))
                        .foregroundStyle(TNColor.textQuaternary)
                }
                Spacer()
                Text(accountName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(TNColor.green)
                    .lineLimit(1)
            }
            .padding(.vertical, 9)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("授权方式")
                        .font(.system(size: 13))
                        .foregroundStyle(TNColor.textSecondary)
                    Text("百度网盘开放平台 OAuth 2.0")
                        .font(.system(size: 10))
                        .foregroundStyle(TNColor.textQuaternary)
                }
                Spacer()
                Button("重新授权") {
                    auth.beginLogin()
                }
                .font(.system(size: 12))
                .foregroundStyle(TNColor.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(TNColor.line, lineWidth: 1)
                )
                .buttonStyle(.plain)
            }
            .padding(.vertical, 9)

            HStack {
                Text("退出登录")
                    .font(.system(size: 13))
                    .foregroundStyle(TNColor.textSecondary)
                Spacer()
                Button("退出") {
                    auth.signOut()
                }
                .font(.system(size: 12))
                .foregroundStyle(TNColor.red)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(TNColor.line, lineWidth: 1)
                )
                .buttonStyle(.plain)
            }
            .padding(.vertical, 9)
        }
    }

    private var accountName: String {
        guard let name = auth.account?.displayName, !name.isEmpty else {
            return "获取中…"
        }
        return name
    }
}

private struct SyncCard<Content: View>: View {
    let title: String
    let content: () -> Content

    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(TNColor.textPrimary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tnCard(radius: 14, padding: 16)
    }
}
