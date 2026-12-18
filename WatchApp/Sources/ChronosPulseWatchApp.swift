// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 AtomGradient. All rights reserved.

import SwiftUI
#if canImport(WatchHealthCore)
import WatchHealthCore
#endif
import WatchKit

@main
struct ChronosPulseWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) var appDelegate
    @StateObject private var manager: WatchHealthLearnerManager

    init() {
        WatchHealthLearnerManager.configureSandboxEnvironment()
        _manager = StateObject(wrappedValue: WatchHealthLearnerManager.shared)
    }

    var body: some Scene {
        WindowGroup {
            WatchContentView(manager: manager)
                .onAppear {
                    manager.startSilentMonitoring()
                }
        }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            switch task {
            case let refreshTask as WKApplicationRefreshBackgroundTask:
                Task { @MainActor in
                    await WatchHealthLearnerManager.shared.harvestIncrementalAndRelay(reason: "bg_refresh")
                    WatchHealthLearnerManager.shared.scheduleNextSilentRefresh()
                    refreshTask.setTaskCompletedWithSnapshot(false)
                }
            default:
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

struct WatchContentView: View {
    @ObservedObject var manager: WatchHealthLearnerManager
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            WatchHomeView(manager: manager)
            WatchDetailView(manager: manager)
        }
        .tabViewStyle(.verticalPage)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                manager.refreshOnForegroundActive()
            }
        }
    }
}

struct WatchHomeView: View {
    @ObservedObject var manager: WatchHealthLearnerManager
    @State private var isSyncing = false

    private var needsAuthorization: Bool {
        manager.guardianState == .unauthorized
    }

    private var isRefreshing: Bool {
        manager.isRefreshingWrist || isSyncing || manager.guardianState == .syncing
    }

    private var ringColor: Color {
        if needsAuthorization { return WatchTheme.neutralGray }
        if manager.guardianState == .failed { return WatchTheme.careAmber }
        return manager.wearState == .onWrist ? WatchTheme.calmTurquoise : WatchTheme.neutralGray
    }

    private var ringSymbol: String {
        switch manager.wearState {
        case .charging: return "bolt.heart"
        case .offWrist, .unknown: return "applewatch"
        case .onWrist: return "waveform.path.ecg"
        }
    }

    private var primaryStatusTitle: String {
        if needsAuthorization { return "允许读取健康数据后开始守护" }
        switch manager.wearState {
        case .charging: return "充电中 · 暂停采集"
        case .offWrist: return "未佩戴 · 暂停采集"
        case .onWrist: return "在腕守护中"
        case .unknown: return "静默待命"
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [ringColor, ringColor.opacity(0.38)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 5
                    )
                    .frame(width: 48, height: 48)
                Image(systemName: ringSymbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(ringColor)
            }

            Text(primaryStatusTitle)
                .font(.headline)
                .fontDesign(.rounded)
                .foregroundStyle(WatchTheme.inkPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            Text(manager.statusText)
                .font(.caption2)
                .foregroundStyle(WatchTheme.inkSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(1)

            Spacer(minLength: 2)

            if needsAuthorization {
                Button("授权健康数据") {
                    manager.startSilentMonitoring()
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(WatchTheme.calmTurquoise.opacity(0.32))
            } else {
                HStack(spacing: 6) {
                    Button("现在同步") {
                        guard !isRefreshing else { return }
                        isSyncing = true
                        Task { @MainActor in
                            defer { isSyncing = false }
                            await manager.harvestIncrementalAndRelay(reason: "manual_tap")
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(WatchTheme.calmTurquoise.opacity(0.28))
                    .disabled(isRefreshing)

                    Button("示例流") {
                        guard !isRefreshing else { return }
                        Task { @MainActor in
                            await manager.injectFiveDayDemoTraceAndRelay()
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.bordered)
                    .disabled(isRefreshing)
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(WatchTheme.calmTurquoise.gradient.opacity(0.30), for: .tabView)
    }
}

struct WatchDetailView: View {
    @ObservedObject var manager: WatchHealthLearnerManager

    private var wearText: String {
        switch manager.wearState {
        case .onWrist: return "在腕佩戴"
        case .offWrist: return "未佩戴"
        case .charging: return "充电中"
        case .unknown: return "待确认"
        }
    }

    var body: some View {
        List {
            Section {
                row("手腕状态", wearText)
                row("认知代际", "第 \(manager.currentGeneration) 代")
                row("已学习窗口", "\(manager.stepCounter) 条")
                row("归档待传", "\(manager.pendingTransferCount)")
                row("iPhone 确认", manager.phoneAckedGeneration > 0 ? "第 \(manager.phoneAckedGeneration) 代" : "等待回执")
                row("安全密钥协商", manager.pairedPhonePubkey != nil ? "X25519 已绑定" : "本地血统封包")
            } footer: {
                Text("基于 ChronosLearnKit v0.6.17，所有生理记忆仅在手表与配对 iPhone 间端到端加密传输。")
                    .font(.caption2)
                    .foregroundStyle(WatchTheme.inkSecondary)
            }
        }
        .containerBackground(WatchTheme.bgSurface.gradient, for: .tabView)
    }

    private func row(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(WatchTheme.inkSecondary)
            Text(value)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(WatchTheme.inkPrimary)
        }
        .padding(.vertical, 2)
    }
}
