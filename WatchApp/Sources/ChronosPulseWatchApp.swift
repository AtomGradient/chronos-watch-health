// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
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
                .task {
                    if ProcessInfo.processInfo.arguments.contains("--verify-and-capture-live") {
                        await manager.runAutomatedVerificationAndCaptureIfRequested()
                    } else {
                        manager.startSilentMonitoring()
                    }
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

    private var metricsSummaryLine: String? {
        var parts: [String] = []
        if let hrv = manager.latestHRVMs {
            parts.append("HRV \(Int(hrv.rounded()))ms")
        }
        if let rhr = manager.latestRHRBpm {
            parts.append("RHR \(Int(rhr.rounded()))")
        }
        if let slp = manager.latestSleepHours {
            parts.append(String(format: "睡眠 %.1fh", slp))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text("Pulse")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WatchTheme.calmTurquoise)
                Spacer()
                Text(manager.currentGeneration > 0 ? "#\(manager.currentGeneration)" : "v0.8.0")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(WatchTheme.inkSecondary)
            }
            .padding(.horizontal, 4)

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
                    .frame(width: 44, height: 44)
                Image(systemName: ringSymbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(ringColor)
            }

            Text(primaryStatusTitle)
                .font(.headline)
                .fontDesign(.rounded)
                .foregroundStyle(WatchTheme.inkPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(1)

            if let metrics = metricsSummaryLine {
                Text(metrics)
                    .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(WatchTheme.calmTurquoise)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(WatchTheme.bgSurface.opacity(0.88), in: Capsule())
                    .lineLimit(1)
            }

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
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [WatchTheme.calmTurquoise.opacity(0.24), WatchTheme.bgCanvas],
                startPoint: .top,
                endPoint: .bottom
            )
        )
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

    private var syncHeadline: String {
        if manager.pairedPhonePubkey != nil {
            if manager.lastExportedBundleBytes > 0 {
                return String(format: "X25519 端到端加密 (%.1f KB)", Double(manager.lastExportedBundleBytes) / 1024.0)
            }
            return "X25519 已绑定配对 iPhone"
        }
        return "本地端到端加密封包"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption2)
                    .foregroundStyle(WatchTheme.calmTurquoise)
                Text("端到端加密同步")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WatchTheme.inkPrimary)
                Spacer()
                Text("v0.8.0")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(WatchTheme.inkSecondary)
            }
            .padding(.top, 4)
            .padding(.bottom, 2)

            row("佩戴与同步状态", "\(wearText) · 第 \(manager.currentGeneration) 版 (\(manager.stepCounter) 条)")
            row("密钥协商", syncHeadline)
            if let clue = manager.latestOwnerClueSummary, !clue.isEmpty {
                row("已关联生活线索", clue)
            } else {
                row("iPhone 同步确认", manager.phoneAckedGeneration > 0 ? "已同步至第 \(manager.phoneAckedGeneration) 版" : "等待配对确认")
            }

            Spacer(minLength: 0)

            Text("ChronosLearnKit v0.8.0 · 生理记忆不出端")
                .font(.system(size: 9.5))
                .foregroundStyle(WatchTheme.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.bottom, 2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [WatchTheme.calmTurquoise.opacity(0.18), WatchTheme.bgCanvas],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .containerBackground(WatchTheme.bgSurface.gradient, for: .tabView)
    }

    private func row(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(WatchTheme.inkSecondary)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(WatchTheme.inkPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WatchTheme.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
