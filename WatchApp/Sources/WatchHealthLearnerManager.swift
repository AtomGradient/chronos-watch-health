// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import ChronosLearnKit
import CoreMotion
import Foundation
import HealthKit
import ImageIO
import SwiftUI
import WatchConnectivity
#if canImport(WatchHealthCore)
import WatchHealthCore
#endif
import WatchKit
import WidgetKit

@MainActor
final class WatchHealthLearnerManager: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchHealthLearnerManager()

    @Published var currentGeneration: Int = 0
    @Published var stepCounter: Int = 0
    @Published var statusText: String = "静默就绪"
    @Published var lastSyncDate: Date? = nil
    @Published var latestBioObservedDate: Date? = nil
    @Published var wearConfirmedDate: Date? = nil
    @Published var latestClosedWindowDate: Date? = nil
    @Published var phoneAckedGeneration: Int = 0
    @Published var isRefreshingWrist: Bool = false
    @Published var wearState: WristWearState = .unknown
    @Published var guardianState: WatchGuardianState = .idle
    @Published var healthAuthorized: Bool = false
    @Published var pendingTransferCount: Int = 0
    @Published var pairedPhonePubkey: String? = nil
    @Published var latestHRVMs: Double? = nil
    @Published var latestRHRBpm: Double? = nil
    @Published var latestSleepHours: Double? = nil
    @Published var latestOwnerClueSummary: String? = nil
    @Published var lastExportedBundleBytes: Int = 0

    private let healthStore = HKHealthStore()
    private var learnerNode: WatchHealthLearnerNode?
    private var liveSequenceID: Int64 = 0
    private var observersInstalled = false

    override private init() {
        Self.configureSandboxEnvironment()
        super.init()
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        hydrateCachedMetadataFromDefaults()
        activateWatchConnectivity()
    }

    @discardableResult
    nonisolated static func keystoreDir() -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChronosPulseWatchKeystore", isDirectory: true)
        _ = try? WatchHealthKeystore.prepare(explicit: dir)
        return dir
    }

    nonisolated static func configureSandboxEnvironment() {
        _ = keystoreDir()
    }

    private static func appSupportDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChronosPulseWatch", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private static func stateDir() -> URL {
        appSupportDir().appendingPathComponent("personal_health_state", isDirectory: true)
    }

    private static func outboxDir() -> URL {
        let d = appSupportDir().appendingPathComponent("wc_outbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func ensureNode() throws -> WatchHealthLearnerNode {
        if let existing = learnerNode {
            return existing
        }
        let ks = Self.keystoreDir()
        _ = try WatchHealthKeystore.prepare(explicit: ks)
        let node = try WatchHealthLearnerNode(
            stateDirURL: Self.stateDir(),
            keystoreDirURL: ks
        )
        learnerNode = node
        currentGeneration = Int(node.currentGenerationID)
        stepCounter = Int(node.stepCounter)
        let activeWear = node.activeWearState()
        if activeWear != .unknown {
            wearState = activeWear
        }
        return node
    }

    func startSilentMonitoring() {
        guard HKHealthStore.isHealthDataAvailable() else {
            // Simulator or HealthKit-unavailable fallback: ready for synthetic demo stream injection
            healthAuthorized = true
            guardianState = currentGeneration > 0 ? .delivered : .idle
            statusText = "就绪（可注入示例生理流）"
            return
        }

        var readTypes = Set<HKObjectType>()
        let qIds: [HKQuantityTypeIdentifier] = [
            .heartRate,
            .restingHeartRate,
            .heartRateVariabilitySDNN,
            .oxygenSaturation,
            .respiratoryRate,
            .stepCount,
            .activeEnergyBurned,
        ]
        for id in qIds {
            if let qt = HKObjectType.quantityType(forIdentifier: id) {
                readTypes.insert(qt)
            }
        }
        if #available(watchOS 9.0, *),
           let wt = HKObjectType.quantityType(forIdentifier: .appleSleepingWristTemperature) {
            readTypes.insert(wt)
        }
        if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            readTypes.insert(sleepType)
        }

        healthStore.requestAuthorization(toShare: nil, read: readTypes) { [weak self] ok, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.healthAuthorized = ok
                self.guardianState = ok ? (self.currentGeneration > 0 ? .delivered : .idle) : .unauthorized
                if ok {
                    self.installHealthObserversIfNeeded()
                    await self.harvestIncrementalAndRelay(reason: "auth_granted")
                }
            }
        }
    }

    /// Simulator / Developer Demo helper: ingests the built-in 5-day physiological baseline + acute shift trace
    /// into `ChronosLearnKit` on Apple Watch and immediately relays an encrypted bundle to the paired iPhone.
    func injectFiveDayDemoTraceAndRelay() async {
        guard !isRefreshingWrist else { return }
        isRefreshingWrist = true
        guardianState = .syncing
        statusText = "正在写入 5 日示例记忆…"
        defer { isRefreshingWrist = false }

        do {
            let node = try ensureNode()
            let trace = WatchHealthDemoData.makeFiveDayTrace(endingAt: Date())
            for obs in trace.baselineObservations {
                _ = try node.ingestObservation(obs)
                updateCachedBioMetric(from: obs)
            }
            for dev in trace.deviationObservations {
                _ = try node.ingestObservation(dev)
                updateCachedBioMetric(from: dev)
            }
            let nowISO = WatchHealthDateParser.formatUTC()
            _ = try node.ingestWearState(
                WristWearObservation(wearState: .onWrist, observedAtUtc: nowISO, validTtlSec: 5400)
            )
            wearState = .onWrist
            wearConfirmedDate = Date()
            latestBioObservedDate = Date()
            latestClosedWindowDate = Date()
            try exportAndRelayCurrentGeneration(node: node, latestHR: 86.0, todaySteps: 6420, todayKcal: 318.0)
            statusText = "已本地加密记录 \(stepCounter) 条 · 无需大模型"
        } catch {
            guardianState = .failed
            statusText = "写入失败：\(error.localizedDescription)"
        }
    }

    func harvestIncrementalAndRelay(reason: String) async {
        guard !isRefreshingWrist else { return }
        isRefreshingWrist = true
        guardianState = .syncing
        statusText = "增量采集中 (\(reason))"
        defer { isRefreshingWrist = false }

        do {
            let node = try ensureNode()
            var ingestedCount = 0
            var latestHR: Double?

            if let hrSample = await queryLatestQuantitySample(.heartRate, unit: HKUnit.count().unitDivided(by: .minute())) {
                latestHR = hrSample.value
                let obs = HealthWindowObservation(
                    channel: "hr",
                    observedAtUtc: WatchHealthDateParser.formatUTC(hrSample.endDate),
                    windowStartUtc: WatchHealthDateParser.formatUTC(hrSample.startDate),
                    value: hrSample.value,
                    unit: "bpm",
                    motion: "resting"
                )
                let res = try node.ingestClosedWindowIfNew(obs, windowEndEpoch: hrSample.endDate.timeIntervalSince1970)
                if res.ingested {
                    ingestedCount += 1
                    latestBioObservedDate = hrSample.endDate
                    latestClosedWindowDate = hrSample.endDate
                }
            }

            if let hrvSample = await queryLatestQuantitySample(.heartRateVariabilitySDNN, unit: HKUnit.secondUnit(with: .milli)) {
                let obs = HealthWindowObservation(
                    channel: "hrv",
                    observedAtUtc: WatchHealthDateParser.formatUTC(hrvSample.endDate),
                    windowStartUtc: WatchHealthDateParser.formatUTC(hrvSample.startDate),
                    value: hrvSample.value,
                    unit: "ms_sdnn",
                    motion: "resting"
                )
                let res = try node.ingestClosedWindowIfNew(obs, windowEndEpoch: hrvSample.endDate.timeIntervalSince1970)
                if res.ingested {
                    ingestedCount += 1
                    latestBioObservedDate = hrvSample.endDate
                    latestClosedWindowDate = hrvSample.endDate
                }
            }

            if let rhrSample = await queryLatestQuantitySample(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute())) {
                let obs = HealthWindowObservation(
                    channel: "rhr",
                    observedAtUtc: WatchHealthDateParser.formatUTC(rhrSample.endDate),
                    windowStartUtc: WatchHealthDateParser.formatUTC(rhrSample.startDate),
                    value: rhrSample.value,
                    unit: "bpm",
                    motion: "resting"
                )
                let res = try node.ingestClosedWindowIfNew(obs, windowEndEpoch: rhrSample.endDate.timeIntervalSince1970)
                if res.ingested {
                    ingestedCount += 1
                    latestClosedWindowDate = rhrSample.endDate
                }
            }

            let batteryState = WKInterfaceDevice.current().batteryState
            let detectedWear: WristWearState = (batteryState == .charging || batteryState == .full)
                ? .charging
                : (latestHR != nil ? .onWrist : wearState)
            if detectedWear != .unknown {
                _ = try node.ingestWearState(
                    WristWearObservation(
                        wearState: detectedWear,
                        observedAtUtc: WatchHealthDateParser.formatUTC()
                    )
                )
                wearState = detectedWear
                wearConfirmedDate = Date()
            }

            let todaySteps = await queryTodayCumulative(.stepCount, unit: .count())
            let todayKcal = await queryTodayCumulative(.activeEnergyBurned, unit: .kilocalorie())

            if ingestedCount > 0 || reason == "manual_tap" {
                try exportAndRelayCurrentGeneration(
                    node: node,
                    latestHR: latestHR,
                    todaySteps: todaySteps.map { Int($0) },
                    todayKcal: todayKcal
                )
                statusText = "已同步第 \(currentGeneration) 版记忆"
            } else {
                publishLiveSnapshot(
                    generationID: Int32(currentGeneration),
                    latestHR: latestHR,
                    todaySteps: todaySteps.map { Int($0) },
                    todayKcal: todayKcal
                )
                guardianState = currentGeneration > 0 ? .delivered : .idle
                statusText = "静默守护中"
            }
        } catch {
            guardianState = .failed
            statusText = "采集异常：\(error.localizedDescription)"
        }
    }

    private func exportAndRelayCurrentGeneration(
        node: WatchHealthLearnerNode,
        latestHR: Double?,
        todaySteps: Int?,
        todayKcal: Double?
    ) throws {
        let bundleURL = Self.outboxDir()
            .appendingPathComponent("watch_health_gen_\(UUID().uuidString).chronosbundle")
        let gen: Int32
        if let peerPub = pairedPhonePubkey, peerPub.hasPrefix("chrpk1_") {
            gen = try node.commitAndExportBundle(to: bundleURL, peerPhonePubkey: peerPub)
        } else {
            // Simulator / pre-key-exchange local pairing passphrase envelope; zero raw vault key on wire
            gen = try node.commitAndExportBundle(to: bundleURL, passphrase: WatchHealthConstants.lineageID)
        }
        currentGeneration = Int(gen)
        stepCounter = Int(node.stepCounter)
        lastSyncDate = Date()
        guardianState = .delivered
        if let attrs = try? FileManager.default.attributesOfItem(atPath: bundleURL.path),
           let sz = attrs[.size] as? NSNumber {
            lastExportedBundleBytes = sz.intValue
        }

        if WCSession.isSupported(), WCSession.default.activationState == .activated {
            WCSession.default.transferFile(
                bundleURL,
                metadata: [
                    "generation_id": Int(gen),
                    "sealed_mode": (pairedPhonePubkey?.hasPrefix("chrpk1_") == true) ? "peer_pubkey" : "lineage_passphrase",
                ]
            )
            pendingTransferCount = WCSession.default.outstandingFileTransfers.count
        }
        publishLiveSnapshot(
            generationID: gen,
            latestHR: latestHR,
            todaySteps: todaySteps,
            todayKcal: todayKcal
        )
        persistComplicationSnapshot()
    }

    private func publishLiveSnapshot(
        generationID: Int32,
        latestHR: Double?,
        todaySteps: Int?,
        todayKcal: Double?
    ) {
        liveSequenceID += 1
        let now = Date()
        let snap = WristLiveSnapshot(
            sourceGenerationID: generationID,
            sequenceID: liveSequenceID,
            wearState: wearState,
            recentHeartRateBpm: latestHR,
            todaySteps: todaySteps,
            todayActiveKcal: todayKcal,
            motion: "resting",
            observedAtUtc: WatchHealthDateParser.formatUTC(now),
            validUntilUtc: WatchHealthDateParser.formatUTC(now.addingTimeInterval(5400))
        )
        guard let data = try? JSONEncoder().encode(snap),
              let json = String(data: data, encoding: .utf8),
              WCSession.isSupported(),
              WCSession.default.activationState == .activated else {
            return
        }
        let session = WCSession.default
        var ctx = session.applicationContext
        ctx[WatchHealthConstants.liveSnapshotContextKey] = json
        if let watchPub = try? WatchHealthLearnerNode.devicePublicKey(keystoreDir: Self.keystoreDir()) {
            ctx[WatchHealthConstants.watchPubkeyContextKey] = watchPub
        }
        try? session.updateApplicationContext(ctx)
        if session.isReachable {
            session.sendMessage([WatchHealthConstants.liveSnapshotContextKey: json], replyHandler: nil, errorHandler: nil)
        }
    }

    private func installHealthObserversIfNeeded() {
        guard !observersInstalled,
              let hrType = HKObjectType.quantityType(forIdentifier: .heartRate) else {
            return
        }
        observersInstalled = true
        let query = HKObserverQuery(sampleType: hrType, predicate: nil) { [weak self] _, completion, error in
            guard error == nil else {
                completion()
                return
            }
            Task { @MainActor [weak self] in
                defer { completion() }
                await self?.harvestIncrementalAndRelay(reason: "hk_observer")
            }
        }
        healthStore.execute(query)
    }

    private func queryLatestQuantitySample(
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit
    ) async -> (value: Double, startDate: Date, endDate: Date)? {
        guard HKHealthStore.isHealthDataAvailable(),
              let qt = HKObjectType.quantityType(forIdentifier: id) else {
            return nil
        }
        return await withCheckedContinuation { cont in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let q = HKSampleQuery(sampleType: qt, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                guard let s = samples?.first as? HKQuantitySample else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: (s.quantity.doubleValue(for: unit), s.startDate, s.endDate))
            }
            healthStore.execute(q)
        }
    }

    private func queryTodayCumulative(
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit
    ) async -> Double? {
        guard HKHealthStore.isHealthDataAvailable(),
              let qt = HKObjectType.quantityType(forIdentifier: id) else {
            return nil
        }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let pred = HKQuery.predicateForSamples(withStart: startOfDay, end: Date(), options: .strictStartDate)
        return await withCheckedContinuation { cont in
            let q = HKStatisticsQuery(quantityType: qt, quantitySamplePredicate: pred, options: .cumulativeSum) { _, stats, _ in
                cont.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit))
            }
            healthStore.execute(q)
        }
    }

    private func activateWatchConnectivity() {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        s.delegate = self
        s.activate()
    }

    private func hydrateCachedMetadataFromDefaults() {
        let suite = UserDefaults(suiteName: WatchHealthConstants.watchAppGroupID) ?? .standard
        currentGeneration = suite.integer(forKey: WatchHealthConstants.sharedGenDefaultsKey)
        stepCounter = suite.integer(forKey: WatchHealthConstants.sharedStepsDefaultsKey)
        phoneAckedGeneration = suite.integer(forKey: WatchHealthConstants.sharedPhoneAckedGenKey)
        let syncEpoch = suite.double(forKey: WatchHealthConstants.sharedLastSyncEpochKey)
        if syncEpoch > 0 {
            lastSyncDate = Date(timeIntervalSince1970: syncEpoch)
        }
        let bioEpoch = suite.double(forKey: WatchHealthConstants.sharedLastBioEpochKey)
        if bioEpoch > 0 {
            latestBioObservedDate = Date(timeIntervalSince1970: bioEpoch)
        }
        let closedEpoch = suite.double(forKey: WatchHealthConstants.sharedLastClosedWindowEpochKey)
        if closedEpoch > 0 {
            latestClosedWindowDate = Date(timeIntervalSince1970: closedEpoch)
        }
        let rawWear = suite.integer(forKey: WatchHealthConstants.sharedWearStateKey)
        wearState = WristWearState(rawValue: Int32(rawWear)) ?? .unknown
    }

    private func persistComplicationSnapshot() {
        let suite = UserDefaults(suiteName: WatchHealthConstants.watchAppGroupID) ?? .standard
        suite.set(currentGeneration, forKey: WatchHealthConstants.sharedGenDefaultsKey)
        suite.set(stepCounter, forKey: WatchHealthConstants.sharedStepsDefaultsKey)
        suite.set(Int(wearState.rawValue), forKey: WatchHealthConstants.sharedWearStateKey)
        suite.set(Date().timeIntervalSince1970, forKey: WatchHealthConstants.sharedWearObservedEpochKey)
        if let sync = lastSyncDate {
            suite.set(sync.timeIntervalSince1970, forKey: WatchHealthConstants.sharedLastSyncEpochKey)
        }
        if let bio = latestBioObservedDate {
            suite.set(bio.timeIntervalSince1970, forKey: WatchHealthConstants.sharedLastBioEpochKey)
        }
        if let cw = latestClosedWindowDate {
            suite.set(cw.timeIntervalSince1970, forKey: WatchHealthConstants.sharedLastClosedWindowEpochKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    func refreshOnForegroundActive() {
        if WCSession.isSupported(), WCSession.default.activationState == .activated {
            consumeIncomingContext(WCSession.default.receivedApplicationContext)
            pendingTransferCount = WCSession.default.outstandingFileTransfers.count
        }
    }

    func scheduleNextSilentRefresh() {
        let fireDate = Date().addingTimeInterval(15 * 60)
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: fireDate, userInfo: nil) { _ in }
    }

    private func consumeIncomingContext(_ ctx: [String: Any]) {
        if let pub = ctx[WatchHealthConstants.phonePubkeyContextKey] as? String, pub.hasPrefix("chrpk1_") {
            pairedPhonePubkey = pub
        }
        if let ack = ctx[WatchHealthConstants.phoneAckGenContextKey] as? Int, ack > phoneAckedGeneration {
            phoneAckedGeneration = ack
            let suite = UserDefaults(suiteName: WatchHealthConstants.watchAppGroupID) ?? .standard
            suite.set(ack, forKey: WatchHealthConstants.sharedPhoneAckedGenKey)
        }
        if let clueJSON = ctx[WatchHealthConstants.ownerClueMessageKey] as? String,
           let data = clueJSON.data(using: .utf8),
           let clue = try? JSONDecoder().decode(OwnerHealthClue.self, from: data),
           let node = try? ensureNode() {
            _ = try? node.applyOwnerClue(clue)
            stepCounter = Int(node.stepCounter)
            latestOwnerClueSummary = clue.text
        }
        if let outcomeJSON = ctx[WatchHealthConstants.reminderOutcomeMessageKey] as? String,
           let data = outcomeJSON.data(using: .utf8),
           let feedback = try? JSONDecoder().decode(HealthReminderOutcomeFeedback.self, from: data),
           let node = try? ensureNode() {
            _ = try? node.recordReminderOutcome(feedback)
            stepCounter = Int(node.stepCounter)
        }
    }

    private func updateCachedBioMetric(from obs: HealthWindowObservation) {
        switch obs.channel {
        case "hrv":
            latestHRVMs = obs.value
        case "rhr":
            latestRHRBpm = obs.value
        case "sleep", "sleep_hours":
            latestSleepHours = obs.value > 24.0 ? (obs.value / 60.0) : obs.value
        default:
            break
        }
    }

    func runAutomatedVerificationAndCaptureIfRequested() async {
        guard ProcessInfo.processInfo.arguments.contains("--verify-and-capture-live") else {
            return
        }
        healthAuthorized = true
        let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let capturesDir = docsDir.appendingPathComponent("live_captures", isDirectory: true)
        try? FileManager.default.createDirectory(at: capturesDir, withIntermediateDirectories: true)

        let watchKeystore = Self.keystoreDir()
        var resolvedPhonePubkey = pairedPhonePubkey
        if resolvedPhonePubkey == nil {
            let args = ProcessInfo.processInfo.arguments
            if let idx = args.firstIndex(of: "--peer-phone-pubkey"), idx + 1 < args.count {
                resolvedPhonePubkey = args[idx + 1]
            } else {
                let peerKs = FileManager.default.temporaryDirectory
                    .appendingPathComponent("paired_phone_ks_\(UUID().uuidString)", isDirectory: true)
                resolvedPhonePubkey = try? PhoneHealthCompanionNode.devicePublicKey(keystoreDir: peerKs)
                try? FileManager.default.removeItem(at: peerKs)
                _ = try? WatchHealthKeystore.prepare(explicit: watchKeystore)
            }
        }
        if let pub = resolvedPhonePubkey, pub.hasPrefix("chrpk1_") {
            pairedPhonePubkey = pub
        }

        await injectFiveDayDemoTraceAndRelay()

        let homeURL = capturesDir.appendingPathComponent("00-apple-watch-wrist-learner.png")
        var captured: [String] = []
        if renderWatchViewPNG(WatchHomeView(manager: self), to: homeURL) {
            captured.append(homeURL.lastPathComponent)
        }

        if let node = try? ensureNode() {
            let clue = OwnerHealthClue(
                timestampUtc: WatchHealthDateParser.formatUTC(),
                topic: "owner_health_context",
                text: "已关联熬夜与双份冰美式线索"
            )
            _ = try? node.applyOwnerClue(clue)
            latestOwnerClueSummary = clue.text
            stepCounter = Int(node.stepCounter)
            try? exportAndRelayCurrentGeneration(node: node, latestHR: 86.0, todaySteps: 6420, todayKcal: 318.0)
            phoneAckedGeneration = currentGeneration
        }

        let syncURL = capturesDir.appendingPathComponent("04-apple-watch-encrypted-sync.png")
        if renderWatchViewPNG(WatchDetailView(manager: self), to: syncURL) {
            captured.append(syncURL.lastPathComponent)
        }

        let watchPub = (try? WatchHealthLearnerNode.devicePublicKey(keystoreDir: watchKeystore)) ?? ""
        var hwMachine = "Watch"
        var size: Int = 0
        if sysctlbyname("hw.machine", nil, &size, nil, 0) == 0, size > 0 {
            var buf = [CChar](repeating: 0, count: size)
            if sysctlbyname("hw.machine", &buf, &size, nil, 0) == 0 {
                hwMachine = String(cString: buf)
            }
        }
        let receipt: [String: Any] = [
            "ok": captured.count == 2 && currentGeneration >= 2,
            "sdk": "ChronosLearnKit",
            "version": "0.8.0",
            "hardware_machine": hwMachine,
            "system_version": WKInterfaceDevice.current().systemVersion,
            "device_model": WKInterfaceDevice.current().model,
            "watch_device_pubkey": watchPub,
            "paired_phone_pubkey": pairedPhonePubkey ?? "",
            "current_generation": currentGeneration,
            "step_counter": stepCounter,
            "wear_state": "onWrist",
            "last_exported_bundle_bytes": lastExportedBundleBytes,
            "live_captures": captured,
            "timestamp_utc": WatchHealthDateParser.formatUTC(),
        ]
        if let jsonData = try? JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys]) {
            try? jsonData.write(to: docsDir.appendingPathComponent("watch_runtime_receipt.json"), options: .atomic)
        }
    }

    private func renderWatchViewPNG<V: View>(_ content: V, to destinationURL: URL) -> Bool {
        // Exact Apple Watch Retina 410x502 px (@2x of 205x251 pt)
        let framed = content
            .frame(width: 205, height: 251)
            .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
            .background(Color.black)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: framed)
        renderer.scale = 2.0
        renderer.isOpaque = true
        guard let cgImage = renderer.cgImage else {
            return false
        }
        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outData, "public.png" as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            return false
        }
        do {
            try (outData as Data).write(to: destinationURL, options: .atomic)
            return true
        } catch {
            return false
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
            self.consumeIncomingContext(received)
            if let watchPub = try? WatchHealthLearnerNode.devicePublicKey(keystoreDir: Self.keystoreDir()) {
                var ctx = WCSession.default.applicationContext
                ctx[WatchHealthConstants.watchPubkeyContextKey] = watchPub
                try? WCSession.default.updateApplicationContext(ctx)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let copy = applicationContext.compactMapValues { $0 as? String }
        let ack = applicationContext[WatchHealthConstants.phoneAckGenContextKey] as? Int
        Task { @MainActor [weak self] in
            var merged: [String: Any] = copy
            if let ack { merged[WatchHealthConstants.phoneAckGenContextKey] = ack }
            self?.consumeIncomingContext(merged)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let clueJSON = message[WatchHealthConstants.ownerClueMessageKey] as? String
        let outcomeJSON = message[WatchHealthConstants.reminderOutcomeMessageKey] as? String
        let pub = message[WatchHealthConstants.phonePubkeyContextKey] as? String
        Task { @MainActor [weak self] in
            var dict: [String: Any] = [:]
            if let clueJSON { dict[WatchHealthConstants.ownerClueMessageKey] = clueJSON }
            if let outcomeJSON { dict[WatchHealthConstants.reminderOutcomeMessageKey] = outcomeJSON }
            if let pub { dict[WatchHealthConstants.phonePubkeyContextKey] = pub }
            self?.consumeIncomingContext(dict)
        }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let url = fileTransfer.file.fileURL
        let remaining = session.outstandingFileTransfers.count
        if error == nil {
            try? FileManager.default.removeItem(at: url)
        }
        Task { @MainActor [weak self] in
            self?.pendingTransferCount = remaining
        }
    }
}
