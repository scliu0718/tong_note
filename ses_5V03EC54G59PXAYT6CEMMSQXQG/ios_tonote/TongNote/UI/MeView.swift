import Foundation
import SwiftUI

struct MeView: View {
    @EnvironmentObject private var auth: AuthState
    @EnvironmentObject private var avatarStore: AvatarStore
    @EnvironmentObject private var notesStore: NoteStore
    @EnvironmentObject private var sync: SyncEngine

    let onOpenSync: () -> Void
    let onOpenDevices: () -> Void
    let onOpenTrash: () -> Void
    let onOpenGuide: () -> Void
    let onLogout: () -> Void

    @State private var showAvatarPicker = false
    @State private var showAbout = false
    @State private var quota: Quota?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("我的")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(TNColor.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            ScrollView {
                VStack(spacing: 14) {
                    accountCard
                    storageCard
                    menuCard
                    logoutCard
                    Text("同笔记 · 数据属于你自己\n无需订阅 · 无服务器存储")
                        .font(.system(size: 10))
                        .foregroundStyle(TNColor.textQuaternary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.top, 2)
                        .padding(.bottom, 18)
                }
                .padding(.horizontal, 16)
            }
        }
        .background(TNColor.background.ignoresSafeArea())
        .sheet(isPresented: $showAvatarPicker) {
            AvatarPickerSheet()
        }
        .sheet(isPresented: $showAbout) {
            AboutSheet(
                onOpenGuide: {
                    showAbout = false
                    onOpenGuide()
                },
                onClose: { showAbout = false }
            )
        }
        .task(id: auth.account?.uk) {
            await loadQuota()
        }
    }

    private var accountName: String {
        guard let name = auth.account?.displayName, !name.isEmpty else {
            return "正在获取百度账号…"
        }
        return name
    }

    private var accountSubtitle: String {
        guard let account = auth.account else { return "百度网盘账号已授权" }
        if let uk = account.uk, uk != 0 {
            return "百度网盘 · 已授权 · uk \(uk)"
        }
        return "百度网盘 · 已授权"
    }

    private var accountCard: some View {
        Button {
            showAvatarPicker = true
        } label: {
            HStack(spacing: 14) {
                AvatarGlyphView(preset: avatarStore.current(), size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("当前百度账号")
                        .font(.system(size: 11))
                        .foregroundStyle(TNColor.textQuaternary)
                    Text(accountName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(TNColor.textPrimary)
                        .lineLimit(1)
                    Text(accountSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(TNColor.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(syncStatusLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(syncStatusColor)
            }
            .tnCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var syncStatusLabel: String {
        switch sync.status.state {
        case .success: return "已同步"
        case .syncing: return "同步中"
        case .failed: return "同步失败"
        case .idle: return "待同步"
        }
    }

    private var syncStatusColor: Color {
        switch sync.status.state {
        case .success: return TNColor.green
        case .syncing: return TNColor.amber
        case .failed: return TNColor.red
        case .idle: return TNColor.textQuaternary
        }
    }

    private var storageCard: some View {
        let total = quota?.total ?? 0
        let used = quota?.used ?? 0
        let progress = total > 0 ? min(max(Double(used) / Double(total), 0), 1) : 0
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(quota == nil ? "—" : TNDateFormat.byteString(used))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(TNColor.textPrimary)
                Text(" / \(quota == nil ? "—" : TNDateFormat.byteString(total))")
                    .font(.system(size: 11))
                    .foregroundStyle(TNColor.textQuaternary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color(hex: 0xE5E5E8))
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(TNColor.baiduBlue)
                        .frame(width: proxy.size.width * CGFloat(progress))
                }
            }
            .frame(height: 6)
            .padding(.top, 11)

            Text("百度网盘 · 笔记 \(notesStore.contentNotes.count) 篇 · 以网盘用量为准")
                .font(.system(size: 11))
                .foregroundStyle(TNColor.textQuaternary)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tnCard()
    }

    private var menuCard: some View {
        VStack(spacing: 0) {
            MeItem(
                icon: "arrow.triangle.2.circlepath",
                label: "同步与存储",
                iconBackground: TNColor.greenTint,
                iconTint: TNColor.green,
                trailing: sync.status.lastSyncDate == nil
                    ? ""
                    : TNDateFormat.shortTime(sync.status.lastSyncDate),
                action: onOpenSync
            )
            TopBarDivider()
            MeItem(
                icon: "iphone",
                label: "登录设备",
                iconBackground: TNColor.baiduTint,
                iconTint: TNColor.baiduDeep,
                trailing: "",
                action: onOpenDevices
            )
            TopBarDivider()
            MeItem(
                icon: "trash",
                label: "回收站",
                iconBackground: TNColor.inputBackground,
                iconTint: TNColor.textTertiary,
                trailing: notesStore.trashNotes.isEmpty ? "" : "\(notesStore.trashNotes.count)",
                action: onOpenTrash
            )
            TopBarDivider()
            MeItem(
                icon: "info.circle",
                label: "关于与帮助",
                iconBackground: TNColor.inputBackground,
                iconTint: TNColor.textTertiary,
                trailing: "",
                action: { showAbout = true }
            )
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var logoutCard: some View {
        Button(action: onLogout) {
            Text("退出登录")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(TNColor.red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func loadQuota() async {
        if auth.isDemoMode {
            quota = Quota(total: 2_000_000_000_000, used: 2_400_000_000)
            return
        }
        do {
            let token = try await BaiduPanClient.shared.validToken()
            quota = try await BaiduPanClient.shared.quota(token: token)
        } catch {
            quota = nil
            print("[TongNote] 获取网盘容量失败：\(error.localizedDescription)")
        }
    }
}

private struct MeItem: View {
    let icon: String
    let label: String
    let iconBackground: Color
    let iconTint: Color
    let trailing: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(iconBackground)
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(iconTint)
                }
                .frame(width: 30, height: 30)

                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(TNColor.textPrimary)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(TNColor.greenHover)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 1)
                        .background(TNColor.greenTint)
                        .clipShape(Capsule())
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(TNColor.textQuaternary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AvatarPickerSheet: View {
    @EnvironmentObject private var avatarStore: AvatarStore
    @Environment(\.dismiss) private var dismiss

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "选择头像")
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(AvatarPresets.list) { preset in
                    Button {
                        avatarStore.select(preset.id)
                    } label: {
                        ZStack(alignment: .bottomTrailing) {
                            AvatarGlyphView(preset: preset, size: 56)
                            if avatarStore.currentId == preset.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(TNColor.green)
                                    .background(Circle().fill(Color.white))
                                    .offset(x: 2, y: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 22)
            Spacer(minLength: 0)
            TopBarDivider()
            Button("完成") { dismiss() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(TNColor.greenHover)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
        }
        .background(Color.white)
        .presentationDetents([.height(330)])
    }
}

private struct AboutSheet: View {
    let onOpenGuide: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "关于同笔记")
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [TNColor.green, TNColor.greenHover],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    Text("同")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 52, height: 52)
                .padding(.top, 16)

                Text("同笔记")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(TNColor.textPrimary)
                    .padding(.top, 4)
                Text("版本 1.0.0")
                    .font(.system(size: 11))
                    .foregroundStyle(TNColor.textQuaternary)
                Text("把笔记直接写进你自己的百度网盘：不用订阅、不锁数据，没有中间服务器。笔记以开放格式保存在 /apps/tong_log，可随时查看、导出、迁移，并与 Mac / Windows / Android 端互通。")
                    .font(.system(size: 12))
                    .foregroundStyle(TNColor.textSecondary)
                    .lineSpacing(4)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
            }
            TopBarDivider()
                .padding(.top, 12)

            Button(action: onOpenGuide) {
                HStack(spacing: 10) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(TNColor.green)
                    Text("使用帮助")
                        .font(.system(size: 13))
                        .foregroundStyle(TNColor.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(TNColor.textQuaternary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            TopBarDivider()
            HStack {
                Spacer()
                Button("关闭", action: onClose)
                    .font(.system(size: 14))
                    .foregroundStyle(TNColor.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Spacer(minLength: 0)
        }
        .background(Color.white)
        .presentationDetents([.height(430)])
    }
}
