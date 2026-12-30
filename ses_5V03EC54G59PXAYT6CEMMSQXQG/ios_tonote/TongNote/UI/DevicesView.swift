import Foundation
import SwiftUI

struct DevicesView: View {
    @EnvironmentObject private var auth: AuthState
    @Environment(\.dismiss) private var dismiss

    @State private var devices: [DeviceRecord] = []
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var pendingKick: DeviceRecord?

    var body: some View {
        VStack(spacing: 0) {
            header
            TopBarDivider()
            content
        }
        .background(TNColor.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .alert(
            "让这台设备下线？",
            isPresented: Binding(
                get: { pendingKick != nil },
                set: { if !$0 { pendingKick = nil } }
            )
        ) {
            Button("取消", role: .cancel) { pendingKick = nil }
            Button("确认下线", role: .destructive) {
                if let device = pendingKick {
                    Task { @MainActor in await kick(device) }
                }
            }
        } message: {
            Text("「\(pendingKick?.deviceName ?? "")」下次打开或同步时会退出登录。已经写在那台设备上、还没同步的笔记会留在本地。")
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            BackCircleButton { dismiss() }
            Text("登录设备")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(TNColor.textPrimary)
            Spacer()
            Button {
                Task { @MainActor in await load() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(TNColor.textPrimary)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("刷新")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            VStack {
                Spacer()
                ProgressView()
                    .tint(TNColor.green)
                Spacer()
            }
        } else if let errorMessage {
            VStack(spacing: 12) {
                Spacer()
                Text(errorMessage)
                    .font(.system(size: 13))
                    .foregroundStyle(TNColor.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Button("重试") {
                    Task { @MainActor in await load() }
                }
                .buttonStyle(
                    TNPillButtonStyle(
                        background: TNColor.green,
                        foreground: .white,
                        radius: 9
                    )
                )
                Spacer()
            }
        } else if devices.isEmpty {
            VStack {
                Spacer()
                Text("暂无登录设备")
                    .font(.system(size: 13))
                    .foregroundStyle(TNColor.textQuaternary)
                Spacer()
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(devices) { device in
                        deviceRow(device)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 20)
            }
        }
    }

    private func deviceRow(_ device: DeviceRecord) -> some View {
        let isSelf = device.deviceId == DeviceRegistry.shared.identity.deviceId
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(device.deviceName.isEmpty ? "未命名设备" : device.deviceName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(TNColor.textPrimary)
                    .lineLimit(1)
                Text("\(String(device.deviceId.prefix(8)))…")
                    .font(.system(size: 11))
                    .foregroundStyle(TNColor.textQuaternary)
            }
            Spacer()
            if isSelf {
                Text("本机")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(TNColor.green)
            } else if device.kicked {
                Text("已下线")
                    .font(.system(size: 12))
                    .foregroundStyle(TNColor.textQuaternary)
            } else {
                Button("下线") {
                    pendingKick = device
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(TNColor.red)
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }

        if auth.isDemoMode {
            let identity = DeviceRegistry.shared.identity
            devices = [
                DeviceRecord(
                    deviceId: identity.deviceId,
                    deviceName: "iPhone（本机）",
                    sessionId: identity.sessionId,
                    kicked: false
                ),
                DeviceRecord(
                    deviceId: newUUID(),
                    deviceName: "MacBook Pro",
                    sessionId: newUUID(),
                    kicked: false
                ),
                DeviceRecord(
                    deviceId: newUUID(),
                    deviceName: "Windows 工作台",
                    sessionId: newUUID(),
                    kicked: true
                )
            ]
            return
        }

        do {
            let token = try await BaiduPanClient.shared.validToken()
            devices = try await DeviceRegistry.shared.listDevices(token: token)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func kick(_ device: DeviceRecord) async {
        pendingKick = nil
        if auth.isDemoMode {
            if let index = devices.firstIndex(where: { $0.deviceId == device.deviceId }) {
                devices[index].kicked = true
            }
            return
        }
        do {
            let token = try await BaiduPanClient.shared.validToken()
            try await DeviceRegistry.shared.kick(deviceId: device.deviceId, token: token)
        } catch {
            errorMessage = error.localizedDescription
        }
        await load()
    }
}
