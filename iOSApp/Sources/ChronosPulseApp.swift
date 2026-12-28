// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

#if os(iOS)
import SwiftUI
#if canImport(WatchHealthCore)
import WatchHealthCore
#endif

@main
struct ChronosPulseApp: App {
    @StateObject private var manager: PhoneHealthCompanionManager

    init() {
        PhoneHealthCompanionManager.configureSandboxEnvironment()
        _manager = StateObject(wrappedValue: PhoneHealthCompanionManager.shared)
    }

    var body: some Scene {
        WindowGroup {
            HomeView(manager: manager)
                .task {
                    manager.bootstrapServices()
                    await manager.runAutomatedVerificationAndCaptureIfRequested()
                }
                .onOpenURL { url in
                    if url.scheme == "chronospulse" {
                        manager.askMemoryGroundedInsight(
                            question: "请结合近期手腕记录对比我的个人生理基线做全景解读。"
                        )
                    }
                }
        }
    }
}

struct HomeView: View {
    @ObservedObject var manager: PhoneHealthCompanionManager
    @State private var showPrivacySheet = false
    @State private var customQuestion = ""

    private static let cluePresets: [(String, String, String)] = [
        ("熬夜了", "moon.stars", "昨晚熬夜到两点以后才睡"),
        ("喝了浓咖啡", "cup.and.saucer", "中午喝了双份冰美式咖啡"),
        ("高强度训练", "figure.run", "今天进行了高强度训练"),
        ("工作压力大", "cloud.drizzle", "今天连轴转开会压力较大"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    GreetingHeader(
                        guardianState: manager.guardianState,
                        wristWearState: manager.wristWearState,
                        activeUnexpiredBioLoci: manager.activeUnexpiredBioLoci,
                        onTapStatus: { showPrivacySheet = true }
                    )

                    if let err = manager.errorMessage {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(PulseTheme.careAmberInk)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(PulseTheme.quoteNoteBackground, in: RoundedRectangle(cornerRadius: 16))
                    }

                    summaryCard

                    demoRelayButton

                    promptsSection

                    clueSection

                    privacyFooterButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
            .background(PulseTheme.bgCanvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $manager.showInsightSheet) {
                InsightDetailSheet(manager: manager)
            }
            .sheet(isPresented: $showPrivacySheet) {
                PrivacyStatusSheet(manager: manager)
            }
        }
    }

    private var summaryCard: some View {
        let locus = LocusPresentation.resolve(manager.topLocusKey)
        let accent = manager.attentionLevel >= 1 ? PulseTheme.careAmberInk : PulseTheme.accentSage

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: locus.symbolName)
                    .foregroundStyle(accent)
                Text(locus.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                Spacer()
                if manager.syncedGeneration > 0 {
                    Text("同步版本 #\(manager.syncedGeneration)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(PulseTheme.inkSecondary)
                }
            }

            MarkdownInsightView(markdown: manager.latestSilentSummary)

            Divider()

            Button {
                let q = manager.personalizedPrompts.first?.question
                    ?? "对比过去几天的个人基线，最新 hrv、rhr 与 sleep 有哪些偏移？"
                manager.askMemoryGroundedInsight(question: q)
            } label: {
                HStack(spacing: 6) {
                    Text("查看 AI 流式健康解读")
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "arrow.right")
                        .font(.footnote.weight(.semibold))
                }
                .foregroundStyle(PulseTheme.accentSage)
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            PulseTheme.summaryCardFill(attentionLevel: manager.attentionLevel, reduceTransparency: false),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(PulseTheme.hairline, lineWidth: 1)
        }
    }

    private var demoRelayButton: some View {
        Button {
            Task { @MainActor in
                await manager.runSimulatedWatchToPhoneRelayDemo()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "applewatch.radiowaves.left.and.right")
                    .font(.body.weight(.semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(manager.isSimulatingDemo ? "正在加密封包并接力导入…" : "免真表一键体验：注入 5 日手腕记忆接力")
                        .font(.subheadline.weight(.semibold))
                    Text("模拟 Watch 写入 5 日健康记录 -> X25519 端到端加密 -> iPhone 解密分析")
                        .font(.caption2)
                        .opacity(0.85)
                }
                Spacer()
            }
            .foregroundStyle(PulseTheme.bgSurface)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PulseTheme.accentSage, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(manager.isSimulatingDemo)
    }

    private var promptsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("向手腕记忆提问")
                .font(.headline)
                .foregroundStyle(PulseTheme.inkPrimary)

            ForEach(manager.personalizedPrompts) { item in
                Button {
                    manager.askMemoryGroundedInsight(question: item.question)
                } label: {
                    HStack {
                        Text(item.badge)
                            .font(.subheadline)
                            .foregroundStyle(PulseTheme.inkPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(PulseTheme.inkSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(PulseTheme.bgSurface, in: RoundedRectangle(cornerRadius: 16))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16).strokeBorder(PulseTheme.hairline, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                TextField("输入健康问题，或输入任意日常问题体验隐私保护…", text: $customQuestion)
                    .font(.subheadline)
                    .foregroundStyle(PulseTheme.inkPrimary)
                Button("提问") {
                    let q = customQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !q.isEmpty else { return }
                    customQuestion = ""
                    manager.askMemoryGroundedInsight(question: q)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PulseTheme.accentSage)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(PulseTheme.bgSurface, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(PulseTheme.hairline, lineWidth: 1)
            }
        }
    }

    private var clueSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("补充今日生活线索（关联历史健康记忆）")
                .font(.headline)
                .foregroundStyle(PulseTheme.inkPrimary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.cluePresets, id: \.0) { label, icon, sentence in
                        Button {
                            manager.submitSubjectiveClue(sentence)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: icon)
                                Text(label)
                            }
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(PulseTheme.inkPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(PulseTheme.bgSurface, in: Capsule())
                            .overlay { Capsule().strokeBorder(PulseTheme.hairline, lineWidth: 1) }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let banner = manager.clueFeedbackBanner {
                Text(banner)
                    .font(.caption)
                    .foregroundStyle(PulseTheme.accentSage)
            }
        }
    }

    private var privacyFooterButton: some View {
        Button {
            showPrivacySheet = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield")
                    .foregroundStyle(PulseTheme.accentSage)
                Text("查看同步版本、本地加密记忆与端侧隐私状态")
                    .font(.footnote)
                    .foregroundStyle(PulseTheme.inkSecondary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(PulseTheme.inkSecondary)
            }
            .padding(14)
            .background(PulseTheme.bgSurface, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(PulseTheme.hairline, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}

struct InsightDetailSheet: View {
    @ObservedObject var manager: PhoneHealthCompanionManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        Label(
                            manager.zeroGateActive
                                ? "未调用个人记忆（隐私保护）"
                                : "已参考 \(manager.routedSlotCount) 条本地加密记忆",
                            systemImage: manager.zeroGateActive ? "shield.lefthalf.filled" : "lock.doc"
                        )
                        if manager.isStreamingInsight {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("流式生成中…")
                            }
                        } else if manager.usedOnDeviceLLM {
                            Label("端侧模型直出", systemImage: "sparkles")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(PulseTheme.accentSage)

                    MarkdownInsightView(
                        markdown: manager.routedAnswerMarkdown.isEmpty && manager.isStreamingInsight
                            ? "正在结合本地加密记忆生成解读…"
                            : manager.routedAnswerMarkdown
                    )

                    if !manager.routedCapsulePreview.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("相关记忆摘要")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PulseTheme.inkSecondary)
                            Text(manager.routedCapsulePreview)
                                .font(.caption2.monospaced())
                                .foregroundStyle(PulseTheme.inkPrimary)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(PulseTheme.bgSurface, in: RoundedRectangle(cornerRadius: 12))
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(20)
            }
            .background(PulseTheme.bgCanvas.ignoresSafeArea())
            .navigationTitle("个人健康流式解读")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

struct PrivacyStatusSheet: View {
    @ObservedObject var manager: PhoneHealthCompanionManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("隐私与安全架构") {
                    Text("100% 本地运行（ChronosKit v0.8.0+），生理数据与生活线索零云端上传")
                    Text("Apple Watch 与 iPhone 之间采用 X25519 设备公钥端到端加密同步")
                }
                Section("本地加密记忆实时状态") {
                    LabeledContent("当前同步版本", value: "#\(manager.syncedGeneration)")
                    LabeledContent("近期活跃记忆", value: "\(manager.activeHotSlots) 条")
                    LabeledContent("历史加密档案", value: "\(manager.coldRecordCount) 条")
                    LabeledContent("当前关注指标", value: LocusPresentation.resolve(manager.topLocusKey).title)
                    LabeledContent("状态说明", value: manager.silentStatusText)
                }
            }
            .navigationTitle("隐私与记忆状态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
#else
@main
struct ChronosPulseHostStub {
    static func main() {}
}
#endif
