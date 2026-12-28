// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

#if os(iOS)
import ActivityKit
import ChronosLearnKit
import Foundation
import SwiftUI
import UIKit
@preconcurrency import UserNotifications
import WatchConnectivity
#if canImport(WatchHealthCore)
import WatchHealthCore
#endif

@MainActor
final class PhoneHealthCompanionManager: NSObject, ObservableObject, WCSessionDelegate, UNUserNotificationCenterDelegate {
    static let shared = PhoneHealthCompanionManager()

    @Published var syncedGeneration: Int = 0
    @Published var activeHotSlots: Int = 0
    @Published var coldRecordCount: Int = 0
    @Published var topLocusKey: String = "bio:sleep"
    @Published var topShiftScore: Double = 0.0
    @Published var attentionLevel: Int = 0
    @Published var rhythmState: HealthRhythmState = .establishing
    @Published var consecutiveStrainedNights: Int = 0
    @Published var guardianState: PhoneGuardianState = .waitingFirstSync
    @Published var wristWearState: WristWearState = .unknown
    @Published var activeUnexpiredBioLoci: Int = 0
    @Published var latestBioObservedDate: Date? = nil
    @Published var liveTodaySteps: Int? = nil
    @Published var liveTodayActiveKcal: Int? = nil
    @Published var silentStatusText: String = "本地加密记忆引擎静默守护中"
    @Published var latestSilentSummary: String = "戴上 Apple Watch 或点击「注入 5 日手腕记忆接力演示」，体验零云端上传的跨设备加密生理记忆学习。"
    @Published var personalizedPrompts: [PersonalizedPromptItem] = []
    @Published var routedAnswerMarkdown: String = ""
    @Published var routedCapsulePreview: String = ""
    @Published var routedSlotCount: Int = 0
    @Published var zeroGateActive: Bool = false
    @Published var isStreamingInsight: Bool = false
    @Published var usedOnDeviceLLM: Bool = false
    @Published var ownerClueInput: String = ""
    @Published var clueFeedbackBanner: String? = nil
    @Published var showInsightSheet: Bool = false
    @Published var isSimulatingDemo: Bool = false
    @Published var errorMessage: String? = nil

    private var phoneNode: PhoneHealthCompanionNode?
    private var activeInsightTask: Task<Void, Never>?
    private var activeInsightTokenSeq: UInt64 = 0

    override private init() {
        Self.configureSandboxEnvironment()
        super.init()
    }

    private static func documentsDir() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        return docs
    }

    @discardableResult
    nonisolated static func keystoreDir() -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChronosPulseKeystore", isDirectory: true)
        _ = try? WatchHealthKeystore.prepare(explicit: dir)
        return dir
    }

    nonisolated static func configureSandboxEnvironment() {
        _ = keystoreDir()
    }

    private static func appSupportDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChronosPulsePhone", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private static func syncedStateDir() -> URL {
        appSupportDir().appendingPathComponent("synced_personal_health", isDirectory: true)
    }

    private func ensureNode() throws -> PhoneHealthCompanionNode {
        if let existing = phoneNode {
            return existing
        }
        let ks = Self.keystoreDir()
        _ = try WatchHealthKeystore.prepare(explicit: ks)
        let node = try PhoneHealthCompanionNode(
            syncedStateDirURL: Self.syncedStateDir(),
            keystoreDirURL: ks
        )
        phoneNode = node
        return node
    }

    private func writeRuntimeStatusReceipt(
        devicePubkey: String?,
        extraFields: [String: Any] = [:]
    ) {
        let statusURL = Self.documentsDir().appendingPathComponent("chronos_pulse_runtime_status.json")
        let resolvedPubkey = devicePubkey ?? (try? PhoneHealthCompanionNode.devicePublicKey(keystoreDir: Self.keystoreDir())) ?? ""
        var payload: [String: Any] = [
            "ok": errorMessage == nil,
            "version": "0.8.0",
            "device_pubkey": resolvedPubkey,
            "keystore_dir": Self.keystoreDir().lastPathComponent,
            "keystore_exists": FileManager.default.fileExists(atPath: Self.keystoreDir().path),
            "synced_generation": syncedGeneration,
            "active_hot_slots": activeHotSlots,
            "cold_record_count": coldRecordCount,
            "error": errorMessage ?? "",
            "updated_at_utc": WatchHealthDateParser.formatUTC(),
        ]
        for (k, v) in extraFields {
            payload[k] = v
        }
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: statusURL, options: [.atomic])
        }
    }

    func bootstrapServices() {
        Self.configureSandboxEnvironment()
        errorMessage = nil
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .provisional]) { _, _ in }

        var pubkey: String? = nil
        do {
            let ks = Self.keystoreDir()
            pubkey = try PhoneHealthCompanionNode.devicePublicKey(keystoreDir: ks)
            let probeMemDir = Self.appSupportDir().appendingPathComponent("local_companion_probe", isDirectory: true)
            let probeKey = PhoneHealthCompanionNode.readKeystoreVaultKeyIfPresent(
                stateDirURL: probeMemDir,
                keystoreDirURL: ks
            )
            do {
                let localProbe = try ChronosMemory(
                    stateDir: probeMemDir.path,
                    ownerKey: probeKey,
                    tier: .standard,
                    capsuleFormat: .structuredAntiBleed,
                    autoSave: false
                )
                localProbe.close()
            } catch where PhoneHealthCompanionNode.isVaultKeyMismatchError(error) {
                try PhoneHealthCompanionNode.archiveStaleStateDirectory(probeMemDir)
                let recoveredProbe = try ChronosMemory(
                    stateDir: probeMemDir.path,
                    tier: .standard,
                    capsuleFormat: .structuredAntiBleed,
                    autoSave: false
                )
                recoveredProbe.close()
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        if WCSession.isSupported() {
            let s = WCSession.default
            s.delegate = self
            s.activate()
        }
        refreshSummaryFromLocalState()
        writeRuntimeStatusReceipt(devicePubkey: pubkey)
    }

    /// 1-Tap Simulator / No-Hardware Demo:
    /// Simulates an Apple Watch learning 5 days of physiological windows, sealing a zero-raw-key portable bundle
    /// exclusively for this iPhone's sovereign `X25519` public key (`chrpk1_...`), and importing it on iPhone.
    func runSimulatedWatchToPhoneRelayDemo() async {
        guard !isSimulatingDemo else { return }
        isSimulatingDemo = true
        errorMessage = nil
        defer { isSimulatingDemo = false }

        let ks = Self.keystoreDir()
        do {
            let simWatchDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("sim_watch_\(UUID().uuidString)", isDirectory: true)
            let simWatchStateDir = simWatchDir.appendingPathComponent("watch_state", isDirectory: true)
            let simWatchKeystoreDir = simWatchDir.appendingPathComponent("sim_watch_keystore", isDirectory: true)
            let bundleURL = simWatchDir.appendingPathComponent("watch_gen_demo.chronosbundle")
            defer {
                _ = try? WatchHealthKeystore.prepare(explicit: ks)
                try? FileManager.default.removeItem(at: simWatchDir)
            }

            let phonePubkey = try PhoneHealthCompanionNode.devicePublicKey(keystoreDir: ks)
            let simWatch = try WatchHealthLearnerNode(
                stateDirURL: simWatchStateDir,
                keystoreDirURL: simWatchKeystoreDir
            )
            let trace = WatchHealthDemoData.makeFiveDayTrace(endingAt: Date())
            for obs in trace.baselineObservations {
                _ = try simWatch.ingestObservation(obs)
            }
            for dev in trace.deviationObservations {
                _ = try simWatch.ingestObservation(dev)
            }
            _ = try simWatch.ingestWearState(
                WristWearObservation(
                    wearState: .onWrist,
                    observedAtUtc: WatchHealthDateParser.formatUTC(),
                    validTtlSec: 5400
                )
            )
            _ = try simWatch.commitAndExportBundle(to: bundleURL, peerPhonePubkey: phonePubkey)
            simWatch.close()
            _ = try WatchHealthKeystore.prepare(explicit: ks)

            let node = try ensureNode()
            let receipt = try node.importWatchBundle(from: bundleURL)
            syncedGeneration = Int(receipt.generationId)
            guardianState = .synced
            silentStatusText = "已通过 X25519 端到端加密同步第 \(receipt.generationId) 版健康记忆"
            refreshSummaryFromLocalState()
            writeRuntimeStatusReceipt(devicePubkey: phonePubkey)
        } catch {
            _ = try? WatchHealthKeystore.prepare(explicit: ks)
            errorMessage = error.localizedDescription
            writeRuntimeStatusReceipt(devicePubkey: nil)
        }
    }

    func runAutomatedVerificationAndCaptureIfRequested() async {
        guard ProcessInfo.processInfo.arguments.contains("--verify-and-capture-live") else {
            return
        }
        var passedRelays = 0
        await runSimulatedWatchToPhoneRelayDemo()
        if errorMessage == nil && syncedGeneration >= 1 {
            passedRelays += 1
        }
        await runSimulatedWatchToPhoneRelayDemo()
        if errorMessage == nil && syncedGeneration >= 1 {
            passedRelays += 1
        }
        submitSubjectiveClue("昨晚熬夜到两点以后才睡，下午喝了双份冰美式咖啡")

        try? await Task.sleep(nanoseconds: 1_100_000_000)
        let capturesDir = Self.documentsDir().appendingPathComponent("live_captures", isDirectory: true)
        try? FileManager.default.createDirectory(at: capturesDir, withIntermediateDirectories: true)

        var capturedFiles: [String] = []
        if Self.captureActiveWindowPNG(to: capturesDir.appendingPathComponent("01-home-physiological-baseline.png")) {
            capturedFiles.append("01-home-physiological-baseline.png")
        }

        let groundedQuestion = personalizedPrompts.first?.question
            ?? "对比过去几天的个人基线，最新 hrv、rhr 与 sleep 有哪些偏移？"
        askMemoryGroundedInsight(question: groundedQuestion)
        try? await Task.sleep(nanoseconds: 1_100_000_000)
        if Self.captureActiveWindowPNG(to: capturesDir.appendingPathComponent("02-structured-memory-capsule-insight.png")) {
            capturedFiles.append("02-structured-memory-capsule-insight.png")
        }

        showInsightSheet = false
        try? await Task.sleep(nanoseconds: 750_000_000)

        askMemoryGroundedInsight(question: "量子快速傅里叶变换的渐近时间复杂度是多少？")
        try? await Task.sleep(nanoseconds: 1_100_000_000)
        if Self.captureActiveWindowPNG(to: capturesDir.appendingPathComponent("03-privacy-unrelated-query-shield.png")) {
            capturedFiles.append("03-privacy-unrelated-query-shield.png")
        }

        showInsightSheet = false
        try? await Task.sleep(nanoseconds: 600_000_000)

        writeRuntimeStatusReceipt(
            devicePubkey: nil,
            extraFields: [
                "consecutive_relay_imports_verified": passedRelays,
                "live_captures": capturedFiles,
            ]
        )
    }

    private static func captureActiveWindowPNG(to destinationURL: URL) -> Bool {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter { !$0.isHidden && $0.bounds.width > 0 && $0.bounds.height > 0 }
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else {
            return false
        }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = window.screen.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        let image = renderer.image { ctx in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) {
                window.layer.render(in: ctx.cgContext)
            }
        }
        guard let pngData = image.pngData(), !pngData.isEmpty else {
            return false
        }
        do {
            try pngData.write(to: destinationURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    func submitSubjectiveClue(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let node = try ensureNode()
            let clue = OwnerHealthClue(
                timestampUtc: WatchHealthDateParser.formatUTC(),
                topic: "owner_health_context",
                text: trimmed
            )
            let result = try node.applyLocalClueAndPrepareWatchRelay(clue)
            ownerClueInput = ""
            clueFeedbackBanner = "线索已加密记录并更新历史健康分析"

            if WCSession.isSupported(), WCSession.default.activationState == .activated {
                var ctx = WCSession.default.applicationContext
                ctx[WatchHealthConstants.ownerClueMessageKey] = result.watchWireJSON
                try? WCSession.default.updateApplicationContext(ctx)
                if WCSession.default.isReachable {
                    WCSession.default.sendMessage(
                        [WatchHealthConstants.ownerClueMessageKey: result.watchWireJSON],
                        replyHandler: nil,
                        errorHandler: nil
                    )
                }
            }
            refreshSummaryFromLocalState()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Routes `question` against on-device encrypted memory, pops up the insight sheet immediately,
    /// and streams the AI interpretation token-by-token onto `@MainActor` (`routedAnswerMarkdown`).
    func askMemoryGroundedInsight(question: String) {
        activeInsightTask?.cancel()
        phoneNode?.cancelActiveGeneration()
        activeInsightTokenSeq &+= 1
        let turnSeq = activeInsightTokenSeq

        do {
            let node = try ensureNode()
            errorMessage = nil
            routedAnswerMarkdown = ""
            routedCapsulePreview = ""
            routedSlotCount = 0
            zeroGateActive = false
            usedOnDeviceLLM = false
            isStreamingInsight = true
            showInsightSheet = true

            // Execute native C++ ChronosInferKit / ChronosLearnKit streaming on an 8 MiB stack thread
            // rather than Swift Concurrency's 512 KiB cooperative thread stack on physical iOS devices.
            let worker = Thread { [weak self] in
                do {
                    let outcome = try node.streamHealthQuestion(
                        question,
                        fallbackTokenDelayMs: 16,
                        onRouteReady: { routed in
                            Task { @MainActor [weak self] in
                                guard let self, self.activeInsightTokenSeq == turnSeq else { return }
                                self.routedSlotCount = Int(routed.routedSlotCount)
                                self.zeroGateActive = routed.zeroGateActive
                                self.routedCapsulePreview = routed.capsule
                            }
                        },
                        onToken: { piece in
                            var keepGoing = true
                            DispatchQueue.main.async { [weak self] in
                                guard let self, self.activeInsightTokenSeq == turnSeq else {
                                    keepGoing = false
                                    return
                                }
                                self.routedAnswerMarkdown += piece
                            }
                            return keepGoing
                        }
                    )
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.activeInsightTokenSeq == turnSeq else { return }
                        if self.routedAnswerMarkdown.isEmpty {
                            self.routedAnswerMarkdown = outcome.answerText
                        }
                        self.routedSlotCount = Int(outcome.routedSlotCount)
                        self.zeroGateActive = outcome.zeroGateActive
                        self.routedCapsulePreview = outcome.capsule
                        self.usedOnDeviceLLM = outcome.usedOnDeviceLLM
                        self.isStreamingInsight = false
                    }
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.activeInsightTokenSeq == turnSeq else { return }
                        self.isStreamingInsight = false
                        self.errorMessage = error.localizedDescription
                    }
                }
            }
            worker.name = "com.atomgradient.chronospulse.stream-8mb"
            worker.stackSize = 8 * 1024 * 1024
            worker.qualityOfService = .userInitiated
            worker.start()
        } catch {
            isStreamingInsight = false
            errorMessage = error.localizedDescription
        }
    }

    func refreshSummaryFromLocalState() {
        do {
            let node = try ensureNode()
            let summary = try node.analyzePersonalBaseline()
            syncedGeneration = Int(summary.generationID)
            activeHotSlots = Int(summary.activeHotSlots)
            coldRecordCount = Int(summary.coldRecordCount)
            wristWearState = summary.wearState
            rhythmState = summary.rhythmState
            consecutiveStrainedNights = summary.consecutiveStrainedNights
            topLocusKey = summary.topLocusKey
            topShiftScore = summary.topShiftScore
            activeUnexpiredBioLoci = summary.channelShifts.count
            latestSilentSummary = summary.homeBriefMarkdown
            personalizedPrompts = summary.suggestedPrompts
            if let iso = summary.latestBioObservedAtUtc {
                latestBioObservedDate = WatchHealthDateParser.parseISO8601(iso)
            }
            if summary.generationID > 0 {
                guardianState = .synced
            }
            attentionLevel = (summary.rhythmState == .notableShift || summary.rhythmState == .sustainedStrain || summary.rhythmState == .systemAlert) ? 1 : 0
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        let received = session.receivedApplicationContext
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let phonePub = try? PhoneHealthCompanionNode.devicePublicKey(keystoreDir: Self.keystoreDir()) {
                var ctx = WCSession.default.applicationContext
                ctx[WatchHealthConstants.phonePubkeyContextKey] = phonePub
                try? WCSession.default.updateApplicationContext(ctx)
            }
            self.consumeLiveContext(received)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let snapJSON = applicationContext[WatchHealthConstants.liveSnapshotContextKey] as? String
        Task { @MainActor [weak self] in
            if let snapJSON { self?.applyIncomingSnapshotJSON(snapJSON) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let snapJSON = message[WatchHealthConstants.liveSnapshotContextKey] as? String
        Task { @MainActor [weak self] in
            if let snapJSON { self?.applyIncomingSnapshotJSON(snapJSON) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let stagingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("wc_recv_\(UUID().uuidString).chronosbundle")
        try? FileManager.default.copyItem(at: file.fileURL, to: stagingURL)
        let sealedMode = (file.metadata?["sealed_mode"] as? String) ?? "peer_pubkey"

        Task { @MainActor [weak self] in
            defer { try? FileManager.default.removeItem(at: stagingURL) }
            guard let self else { return }
            do {
                let node = try self.ensureNode()
                let pass: String? = (sealedMode == "lineage_passphrase") ? WatchHealthConstants.lineageID : nil
                let receipt = try node.importWatchBundle(from: stagingURL, passphrase: pass)
                self.syncedGeneration = Int(receipt.generationId)
                self.guardianState = .synced
                self.silentStatusText = "已验签同步手表第 \(receipt.generationId) 版加密健康记忆"
                self.refreshSummaryFromLocalState()

                if WCSession.isSupported(), WCSession.default.activationState == .activated {
                    var ctx = WCSession.default.applicationContext
                    ctx[WatchHealthConstants.phoneAckGenContextKey] = Int(receipt.generationId)
                    try? WCSession.default.updateApplicationContext(ctx)
                }
            } catch {
                self.guardianState = .rejected
                self.errorMessage = "导入手表加密记忆失败：\(error.localizedDescription)"
            }
        }
    }

    private func consumeLiveContext(_ ctx: [String: Any]) {
        if let snapJSON = ctx[WatchHealthConstants.liveSnapshotContextKey] as? String {
            applyIncomingSnapshotJSON(snapJSON)
        }
    }

    private func applyIncomingSnapshotJSON(_ json: String) {
        guard let data = json.data(using: .utf8),
              let snap = try? JSONDecoder().decode(WristLiveSnapshot.self, from: data),
              let node = try? ensureNode() else {
            return
        }
        if node.applyLiveSnapshot(snap) {
            wristWearState = snap.wearState
            liveTodaySteps = snap.todaySteps
            liveTodayActiveKcal = snap.todayActiveKcal.map { Int($0) }
        }
    }
}
#endif
