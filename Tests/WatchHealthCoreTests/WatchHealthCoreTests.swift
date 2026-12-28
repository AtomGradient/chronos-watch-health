// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import ChronosLearnKit
import Foundation
import WatchHealthCore
import XCTest

final class WatchHealthCoreTests: XCTestCase {
    private var tempRootURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("chronos_watch_health_tests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        tempRootURL = base
    }

    override func tearDownWithError() throws {
        if let root = tempRootURL {
            try? FileManager.default.removeItem(at: root)
        }
        tempRootURL = nil
        try super.tearDownWithError()
    }

    func testSubMillisecondWatchIngestAndClosedWindowDeduplication() throws {
        let watchDir = tempRootURL.appendingPathComponent("watch_state", isDirectory: true)
        let watch = try WatchHealthLearnerNode(stateDirURL: watchDir)
        defer { watch.close() }

        // Reject malformed observation channels & inverted ranges
        let badObs = HealthWindowObservation(
            channel: "123_BAD",
            observedAtUtc: "2026-11-18T07:00:00Z",
            value: 60.0,
            minVal: 70.0,
            maxVal: 50.0,
            unit: "bpm",
            motion: "resting"
        )
        XCTAssertFalse(badObs.validate())
        XCTAssertThrowsError(try watch.ingestObservation(badObs))

        let trace = WatchHealthDemoData.makeDefaultFiveDayTrace()
        var latenciesMs: [Double] = []
        for obs in trace.baselineObservations {
            let t0 = CFAbsoluteTimeGetCurrent()
            _ = try watch.ingestObservation(obs)
            let t1 = CFAbsoluteTimeGetCurrent()
            latenciesMs.append((t1 - t0) * 1000.0)
        }
        latenciesMs.sort()
        let medianMs = latenciesMs[latenciesMs.count / 2]
        XCTAssertLessThan(medianMs, 5.0, "Expected sub-5ms physiological window ingest on Apple Silicon, got \(medianMs) ms")
        XCTAssertEqual(Int(watch.stepCounter), trace.baselineObservations.count)

        // Closed-window deduplication: re-submitting an identical or older windowEndEpoch must be skipped cleanly
        let latestHRV = trace.baselineObservations.last { $0.channel == "hrv" }!
        let endEpoch = WatchHealthDateParser.parseISO8601(latestHRV.observedAtUtc)!.timeIntervalSince1970
        let dup = try watch.ingestClosedWindowIfNew(latestHRV, windowEndEpoch: endEpoch)
        XCTAssertFalse(dup.ingested)
    }

    func testEndToEndWatchToPhoneEncryptedBundleRelayBaselineShiftAndZeroGate() throws {
        let watchDir = tempRootURL.appendingPathComponent("watch_state", isDirectory: true)
        let phoneDir = tempRootURL.appendingPathComponent("phone_synced_state", isDirectory: true)
        let phoneKeystoreDir = tempRootURL.appendingPathComponent("phone_keystore", isDirectory: true)
        let bundleURL = tempRootURL.appendingPathComponent("relay/watch_gen_1.chronosbundle")

        // 1. iPhone generates its sovereign X25519 device public key (`chrpk1_...`)
        let phonePubkey = try PhoneHealthCompanionNode.devicePublicKey(keystoreDir: phoneKeystoreDir)
        XCTAssertTrue(phonePubkey.hasPrefix("chrpk1_"), "Expected chrpk1_ sovereign pubkey, got \(phonePubkey)")

        // 2. Apple Watch ingests 4 days of personal baseline + Day 5 acute shift + wrist wear state
        let watch = try WatchHealthLearnerNode(stateDirURL: watchDir)
        defer { watch.close() }

        let trace = WatchHealthDemoData.makeDefaultFiveDayTrace()
        for obs in trace.baselineObservations {
            _ = try watch.ingestObservation(obs)
        }
        for dev in trace.deviationObservations {
            _ = try watch.ingestObservation(dev)
        }
        _ = try watch.ingestWearState(
            WristWearObservation(
                wearState: .onWrist,
                observedAtUtc: "2026-11-22T14:55:00Z",
                validTtlSec: 5400
            )
        )
        _ = try watch.applyOwnerClue(trace.ownerClue)

        // 3. Watch commits generation and seals portable bundle strictly for `phonePubkey` (zero raw vault key exposure)
        let exportedGen = try watch.commitAndExportBundle(to: bundleURL, peerPhonePubkey: phonePubkey)
        XCTAssertGreaterThanOrEqual(exportedGen, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.path))

        // 4. Paired iPhone imports the encrypted Watch bundle and evaluates personal baseline shifts
        let phone = try PhoneHealthCompanionNode(
            syncedStateDirURL: phoneDir,
            keystoreDirURL: phoneKeystoreDir
        )
        defer { phone.close() }

        let importReceipt = try phone.importWatchBundle(from: bundleURL)
        XCTAssertEqual(importReceipt.generationId, exportedGen)

        let summary = try phone.analyzePersonalBaseline(nowUtcIso: "2026-11-22T15:10:00Z")
        XCTAssertEqual(summary.generationID, exportedGen)
        XCTAssertEqual(summary.wearState, .onWrist)
        XCTAssertTrue(
            summary.rhythmState == .notableShift || summary.rhythmState == .sustainedStrain,
            "Expected notableShift or sustainedStrain after acute sleep/HRV drop, got \(summary.rhythmState)"
        )
        XCTAssertFalse(summary.recentOwnerClues.isEmpty)
        XCTAssertTrue(summary.homeBriefMarkdown.contains("冰美式咖啡"))

        let hrvShift = summary.channelShifts.first { $0.channel == "hrv" }
        XCTAssertNotNil(hrvShift)
        XCTAssertTrue(hrvShift?.isNotableShift == true)
        XCTAssertEqual(hrvShift?.latestValue ?? 0, 34.0, accuracy: 0.01)

        // 5. Query routing + external LLM closure & privacy protection verification on unrelated query
        let healthAns = try phone.askHealthQuestion(
            "昨晚熬夜 冰美式咖啡 hrv rhr sleep",
            validAtIso: "2026-11-22T15:10:00Z"
        ) { routedCapsule, question in
            "Grounded reply for [\(question)] with \(routedCapsule.count) chars of structured capsule."
        }
        XCTAssertFalse(healthAns.zeroGateActive)
        XCTAssertGreaterThan(healthAns.routedSlotCount, 0)
        XCTAssertEqual(healthAns.capsuleFormat, ChronosLearnCapsuleFormat.structuredAntiBleed.rawValue)
        XCTAssertTrue(healthAns.text.contains("Grounded reply"))

        let oodAns = try phone.askHealthQuestion(
            trace.evaluationQueries["ood_zero_gate_query"]!
        )
        if oodAns.zeroGateActive {
            XCTAssertEqual(oodAns.routedSlotCount, 0)
            XCTAssertTrue(oodAns.capsule.isEmpty)
        }
    }

    func testPhysicalPurgeRightToBeForgotten() throws {
        let watchDir = tempRootURL.appendingPathComponent("watch_purge_state", isDirectory: true)
        let watch = try WatchHealthLearnerNode(stateDirURL: watchDir)
        defer { watch.close() }

        _ = try watch.applyOwnerClue(
            OwnerHealthClue(
                timestampUtc: "2026-11-22T15:00:00Z",
                topic: "private_diary_note",
                text: "Sensitive private symptom note 9941."
            )
        )
        _ = try watch.memory.save()

        let purgeOut = try watch.memory.purge(topic: "private_diary_note", stateDir: watchDir.path)
        XCTAssertGreaterThanOrEqual(purgeOut.purgedHotSlots + purgeOut.purgedColdRecords, 1)
        XCTAssertGreaterThanOrEqual(purgeOut.tombstonesRecorded, 1)

        let postIntrospect = try watch.memory.introspect(includeCold: true, limit: 64)
        XCTAssertFalse(postIntrospect.contains("9941"), "Purged record plaintext must never remain in Hot H or Cold C")
    }

    func testReadOnlySandboxHomeUsesExplicitWritableKeystoreWithoutEperm() throws {
        let oldHome = Darwin.getenv("HOME").flatMap { String(validatingUTF8: $0) }
        let oldKs = Darwin.getenv("CHRONOS_KEYSTORE_DIR").flatMap { String(validatingUTF8: $0) }
        defer {
            if let oldHome {
                _ = Darwin.setenv("HOME", oldHome, 1)
            }
            if let oldKs {
                _ = Darwin.setenv("CHRONOS_KEYSTORE_DIR", oldKs, 1)
            } else {
                _ = Darwin.unsetenv("CHRONOS_KEYSTORE_DIR")
            }
        }

        // Simulate iOS/watchOS read-only container root where `$HOME/.chronos/keys` cannot be created (`rc = -5`)
        let readOnlyHome = tempRootURL.appendingPathComponent("readonly_sandbox_root", isDirectory: true)
        try FileManager.default.createDirectory(at: readOnlyHome, withIntermediateDirectories: true)
        _ = Darwin.chmod(readOnlyHome.path, 0o555)
        defer { _ = Darwin.chmod(readOnlyHome.path, 0o700) }
        _ = Darwin.setenv("HOME", readOnlyHome.path, 1)
        _ = Darwin.unsetenv("CHRONOS_KEYSTORE_DIR")

        let writableKeystore = tempRootURL.appendingPathComponent("Documents/ChronosPulseKeystore", isDirectory: true)
        let watchDir = tempRootURL.appendingPathComponent("sandbox_watch_state", isDirectory: true)
        let phoneDir = tempRootURL.appendingPathComponent("sandbox_phone_state", isDirectory: true)
        let bundleURL = tempRootURL.appendingPathComponent("sandbox_relay/gen1.chronosbundle")

        let phonePubkey = try PhoneHealthCompanionNode.devicePublicKey(keystoreDir: writableKeystore)
        XCTAssertTrue(phonePubkey.hasPrefix("chrpk1_"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: readOnlyHome.appendingPathComponent(".chronos").path))

        let watch = try WatchHealthLearnerNode(stateDirURL: watchDir, keystoreDirURL: writableKeystore)
        _ = try watch.ingestObservation(
            HealthWindowObservation(
                channel: "hrv",
                observedAtUtc: "2026-11-22T07:50:00Z",
                value: 34.0,
                unit: "ms_sdnn",
                motion: "resting"
            )
        )
        let gen = try watch.commitAndExportBundle(to: bundleURL, peerPhonePubkey: phonePubkey)
        watch.close()
        XCTAssertGreaterThanOrEqual(gen, 1)

        let phone = try PhoneHealthCompanionNode(syncedStateDirURL: phoneDir, keystoreDirURL: writableKeystore)
        defer { phone.close() }
        let receipt = try phone.importWatchBundle(from: bundleURL)
        XCTAssertEqual(receipt.generationId, gen)
    }

    func testConsecutiveDistinctWatchVaultRelayImportsSucceedWithoutKeyMismatch() throws {
        let phoneDir = tempRootURL.appendingPathComponent("phone_consecutive_synced_state", isDirectory: true)
        let phoneKeystore = tempRootURL.appendingPathComponent("phone_consecutive_keystore", isDirectory: true)
        let phonePubkey = try PhoneHealthCompanionNode.devicePublicKey(keystoreDir: phoneKeystore)
        XCTAssertTrue(phonePubkey.hasPrefix("chrpk1_"))

        let phone = try PhoneHealthCompanionNode(
            syncedStateDirURL: phoneDir,
            keystoreDirURL: phoneKeystore
        )
        defer { phone.close() }

        let trace = WatchHealthDemoData.makeFiveDayTrace(endingAt: Date())
        var seenVaultIDs = Set<String>()

        for attempt in 1...2 {
            let simWatchRoot = tempRootURL.appendingPathComponent("sim_watch_run_\(attempt)", isDirectory: true)
            let simWatchState = simWatchRoot.appendingPathComponent("watch_state", isDirectory: true)
            let simWatchKeystore = simWatchRoot.appendingPathComponent("sim_watch_keystore", isDirectory: true)
            let bundleURL = simWatchRoot.appendingPathComponent("watch_gen_demo_\(attempt).chronosbundle")

            let simWatch = try WatchHealthLearnerNode(
                stateDirURL: simWatchState,
                keystoreDirURL: simWatchKeystore
            )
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
            if attempt == 2 {
                _ = try simWatch.applyOwnerClue(trace.ownerClue)
            }
            let exportedGen = try simWatch.commitAndExportBundle(to: bundleURL, peerPhonePubkey: phonePubkey)
            simWatch.close()
            _ = try WatchHealthKeystore.prepare(explicit: phoneKeystore)

            let receipt = try phone.importWatchBundle(from: bundleURL)
            XCTAssertEqual(receipt.generationId, exportedGen)

            let vaultData = try Data(contentsOf: phoneDir.appendingPathComponent("vault.json"))
            let vaultObj = try XCTUnwrap(JSONSerialization.jsonObject(with: vaultData) as? [String: Any])
            let vaultID = try XCTUnwrap(vaultObj["vault_id"] as? String)
            seenVaultIDs.insert(vaultID)

            let summary = try phone.analyzePersonalBaseline()
            XCTAssertEqual(summary.generationID, exportedGen)
            XCTAssertGreaterThan(summary.coldRecordCount, 0)
            if attempt == 2 {
                XCTAssertFalse(summary.recentOwnerClues.isEmpty)
                let chipQuestion = try XCTUnwrap(summary.suggestedPrompts.first?.question)
                let liveAns = try phone.askHealthQuestion(chipQuestion)
                XCTAssertFalse(liveAns.zeroGateActive)
                XCTAssertGreaterThan(liveAns.routedSlotCount, 0)

                let oodAns = try phone.askHealthQuestion("量子快速傅里叶变换的渐近时间复杂度是多少？")
                XCTAssertTrue(oodAns.zeroGateActive)
                XCTAssertEqual(oodAns.routedSlotCount, 0)
            }
        }

        XCTAssertEqual(seenVaultIDs.count, 2, "Expected two distinct simulated Watch vault IDs imported consecutively")
        phone.close()

        // Verify fresh cold reopen after consecutive imports succeeds with zero rc=-403
        let reopened = try PhoneHealthCompanionNode(
            syncedStateDirURL: phoneDir,
            keystoreDirURL: phoneKeystore
        )
        defer { reopened.close() }
        let postReopenSummary = try reopened.analyzePersonalBaseline(nowUtcIso: "2026-11-22T15:10:00Z")
        XCTAssertGreaterThanOrEqual(postReopenSummary.generationID, 1)

        // Verify stale/mismatched vault directory recovery in init archives rather than locking in rc=-403
        reopened.close()
        let emptyFreshKeystore = tempRootURL.appendingPathComponent("fresh_reinstalled_keystore", isDirectory: true)
        let recovered = try PhoneHealthCompanionNode(
            syncedStateDirURL: phoneDir,
            keystoreDirURL: emptyFreshKeystore
        )
        defer { recovered.close() }
        XCTAssertNil(recovered.memory)
        let parentEntries = try FileManager.default.contentsOfDirectory(atPath: tempRootURL.path)
        XCTAssertTrue(parentEntries.contains { $0.hasPrefix("phone_consecutive_synced_state.stale_vault_bak_") })
    }

    func testStreamingHealthQuestionEmitsIncrementalTokensAndProtectsPrivacy() throws {
        let watchDir = tempRootURL.appendingPathComponent("stream_watch_state", isDirectory: true)
        let phoneDir = tempRootURL.appendingPathComponent("stream_phone_state", isDirectory: true)
        let phoneKeystore = tempRootURL.appendingPathComponent("stream_phone_keystore", isDirectory: true)
        let bundleURL = tempRootURL.appendingPathComponent("stream_relay/gen1.chronosbundle")

        let phonePubkey = try PhoneHealthCompanionNode.devicePublicKey(keystoreDir: phoneKeystore)
        let watch = try WatchHealthLearnerNode(stateDirURL: watchDir)
        let trace = WatchHealthDemoData.makeDefaultFiveDayTrace()
        for obs in trace.baselineObservations {
            _ = try watch.ingestObservation(obs)
        }
        for dev in trace.deviationObservations {
            _ = try watch.ingestObservation(dev)
        }
        _ = try watch.applyOwnerClue(trace.ownerClue)
        _ = try watch.commitAndExportBundle(to: bundleURL, peerPhonePubkey: phonePubkey)
        watch.close()

        let phone = try PhoneHealthCompanionNode(syncedStateDirURL: phoneDir, keystoreDirURL: phoneKeystore)
        defer { phone.close() }
        _ = try phone.importWatchBundle(from: bundleURL)

        var routeReadyFired = false
        var streamedPieces: [String] = []
        let grounded = try phone.streamHealthQuestion(
            "昨晚熬夜 冰美式咖啡 hrv rhr sleep",
            validAtIso: "2026-11-22T15:10:00Z",
            fallbackTokenDelayMs: 0,
            onRouteReady: { routed in
                routeReadyFired = true
                XCTAssertFalse(routed.zeroGateActive)
                XCTAssertGreaterThan(routed.routedSlotCount, 0)
            },
            streamingLLM: { capsule, q, emit in
                XCTAssertFalse(capsule.isEmpty)
                for tok in ["根据您的", "近期健康记录，", "HRV 有所下降。"] {
                    XCTAssertTrue(emit(tok))
                }
                return "根据您的近期健康记录，HRV 有所下降。"
            },
            onToken: { piece in
                streamedPieces.append(piece)
                return true
            }
        )
        XCTAssertTrue(routeReadyFired)
        XCTAssertEqual(streamedPieces.count, 3)
        XCTAssertEqual(streamedPieces.joined(), grounded.answerText)
        XCTAssertFalse(grounded.zeroGateActive)

        // Verify progressive fallback streaming on unrelated query emits zero internal jargon
        var oodPieces: [String] = []
        let ood = try phone.streamHealthQuestion(
            "量子快速傅里叶变换的渐近时间复杂度是多少？",
            explicitModelDir: "/nonexistent_model_dir_for_fallback_test",
            fallbackTokenDelayMs: 0,
            streamingLLM: nil,
            onToken: { piece in
                oodPieces.append(piece)
                return true
            }
        )
        // Note: if local default model exists in ~/.cache, it uses ChronosInferKit; otherwise progressive fallback.
        XCTAssertGreaterThan(oodPieces.count, 1)
        XCTAssertFalse(ood.answerText.contains("ZERO_GATE"))
        XCTAssertFalse(ood.answerText.contains("capsuleFormat"))
    }

    func testV080PassiveObservationVitalsShuntZeroSlowArbiterBlocking() throws {
        let watchDir = tempRootURL.appendingPathComponent("v080_passive_watch_state", isDirectory: true)
        let watchKeystore = tempRootURL.appendingPathComponent("v080_passive_watch_keystore", isDirectory: true)
        let watch = try WatchHealthLearnerNode(
            stateDirURL: watchDir,
            keystoreDirURL: watchKeystore
        )
        defer { watch.close() }

        final class ArbiterCounterBox: @unchecked Sendable {
            private let lock = NSLock()
            private(set) var syncInvocations: Int = 0
            func increment() {
                lock.lock()
                syncInvocations += 1
                lock.unlock()
            }
        }
        let counterBox = ArbiterCounterBox()
        try watch.memory.session.setLatentArbiterCallback(
            tauAmbig: 0.05,
            arbiter: { cands, _, _, _, _, _ in
                counterBox.increment()
                let decs = cands.map { _ in
                    ChronosLearnArbiterDecision(
                        arbiterClass: 0,
                        srcMask: 1,
                        dstMask: 1,
                        calibratedConfidence: 0.9,
                        generatedTokens: 0,
                        arbiterModelFp64: 1
                    )
                }
                return (0, decs)
            }
        )

        var batch: [HealthWindowObservation] = []
        let baseDate = try XCTUnwrap(WatchHealthDateParser.parseISO8601("2026-12-20T06:00:00Z"))
        for idx in 0..<60 {
            let endDate = baseDate.addingTimeInterval(TimeInterval(idx * 900))
            let startDate = endDate.addingTimeInterval(-900)
            let channel = (idx % 3 == 0) ? "hr" : ((idx % 3 == 1) ? "hrv" : "rhr")
            let unit = (channel == "hrv") ? "ms_sdnn" : "bpm"
            let val = (channel == "hrv") ? Double(58 + (idx % 9)) : Double(61 + (idx % 7))
            batch.append(
                HealthWindowObservation(
                    channel: channel,
                    observedAtUtc: WatchHealthDateParser.formatUTC(endDate),
                    windowStartUtc: WatchHealthDateParser.formatUTC(startDate),
                    value: val,
                    minVal: val - 2.0,
                    maxVal: val + 2.0,
                    sampleCount: 8,
                    unit: unit,
                    motion: "resting"
                )
            )
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        let outcomes = try watch.ingestPassiveVitalsBatch(batch)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        XCTAssertEqual(outcomes.count, 60)
        XCTAssertLessThan(elapsedMs / Double(outcomes.count), 5.0)

        _ = try watch.ingestWearState(
            WristWearObservation(
                wearState: .onWrist,
                observedAtUtc: WatchHealthDateParser.formatUTC(baseDate.addingTimeInterval(60 * 900)),
                validTtlSec: 5400
            )
        )

        // PASSIVE_OBSERVATION must execute with 0 synchronous Tier-2 slow-arbiter invocations
        XCTAssertEqual(counterBox.syncInvocations, 0, "PASSIVE_OBSERVATION vitals stream must never block synchronously on Tier-2 arbiter")
        let tel = try watch.epistemicTelemetry()
        XCTAssertEqual(tel.tier2LatentArbiterInvocations, 0)

        // Verify 256d cognitive handle export structure
        _ = try watch.memory.save()
        let envelope = try watch.exportFederatedCognitiveHandles(limit: 64)
        XCTAssertEqual(envelope.schema, WatchHealthConstants.federatedHandlesEnvelopeSchema)
        XCTAssertEqual(envelope.sdkVersion, "0.8.0")
        XCTAssertFalse(envelope.slots.isEmpty)
        for slot in envelope.slots {
            XCTAssertEqual(slot.spanDimension, 256)
            if slot.activeSpanCount > 0 {
                XCTAssertEqual(slot.spansZ256.count, Int(slot.activeSpanCount) * 256)
            }
        }
    }

    func testV080FederatedBundleMergeCoRecallAndReminderOutcomeFeedback() throws {
        let watchDir = tempRootURL.appendingPathComponent("v080_fed_watch_state", isDirectory: true)
        let watchKeystore = tempRootURL.appendingPathComponent("v080_fed_watch_ks", isDirectory: true)
        let phoneDir = tempRootURL.appendingPathComponent("v080_fed_phone_state", isDirectory: true)
        let phoneKeystore = tempRootURL.appendingPathComponent("v080_fed_phone_ks", isDirectory: true)
        let jarvisDir = tempRootURL.appendingPathComponent("v080_fed_jarvis_state", isDirectory: true)
        let jarvisKeystore = tempRootURL.appendingPathComponent("v080_fed_jarvis_ks", isDirectory: true)

        let phonePubkey = try PhoneHealthCompanionNode.devicePublicKey(keystoreDir: phoneKeystore)
        let jarvisPubkey = try ChronosMemory.devicePublicKey(keystoreDir: jarvisKeystore)
        XCTAssertTrue(phonePubkey.hasPrefix("chrpk1_"))
        XCTAssertTrue(jarvisPubkey.hasPrefix("chrpk1_"))

        // 1. Watch ingests 5-day PASSIVE_OBSERVATION baseline + acute HRV/sleep shift & exports Gen 1 to iPhone
        let watch = try WatchHealthLearnerNode(stateDirURL: watchDir, keystoreDirURL: watchKeystore)
        defer { watch.close() }
        let trace = WatchHealthDemoData.makeDefaultFiveDayTrace()
        _ = try watch.ingestPassiveVitalsBatch(trace.baselineObservations)
        _ = try watch.ingestPassiveVitalsBatch(trace.deviationObservations)
        _ = try watch.ingestWearState(
            WristWearObservation(
                wearState: .onWrist,
                observedAtUtc: "2026-11-22T14:55:00Z",
                validTtlSec: 5400
            )
        )
        let watchBundle1 = tempRootURL.appendingPathComponent("relay/watch_v080_gen1.chronosbundle")
        let gen1 = try watch.commitAndExportBundle(to: watchBundle1, peerPhonePubkey: phonePubkey)
        XCTAssertGreaterThanOrEqual(gen1, 1)

        // 2. iPhone Companion merges Watch Gen 1, then records an owner clue + adopted & dismissed reminder outcomes
        _ = try WatchHealthKeystore.prepare(explicit: phoneKeystore)
        let phone = try PhoneHealthCompanionNode(syncedStateDirURL: phoneDir, keystoreDirURL: phoneKeystore)
        defer { phone.close() }

        let firstMerge = try phone.mergeWatchBundle(from: watchBundle1)
        XCTAssertEqual(firstMerge.mergedGenerationId, gen1)

        _ = try phone.applyLocalClueAndPrepareWatchRelay(trace.ownerClue)

        let adoptedFeedback = HealthReminderOutcomeFeedback(
            reminderID: "rem_evening_wind_down_01",
            topic: "health_reminder_policy",
            actionSummary: "Evening 22:30 gentle recovery sleep and afternoon caffeine cutoff reminder after HRV drop to 34 ms",
            polarity: .adopted,
            observedAtUtc: "2026-11-22T22:35:00Z",
            receiptSource: "chronos_pulse_iphone"
        )
        let dismissedFeedback = HealthReminderOutcomeFeedback(
            reminderID: "rem_midday_interrupt_02",
            topic: "health_reminder_policy",
            actionSummary: "Intrusive midday 14:00 breathing popup during focused afternoon meeting",
            polarity: .dismissed,
            observedAtUtc: "2026-11-22T14:05:00Z",
            receiptSource: "chronos_pulse_iphone"
        )
        let adoptedRes = try phone.recordReminderOutcome(adoptedFeedback)
        let dismissedRes = try phone.recordReminderOutcome(dismissedFeedback)
        XCTAssertFalse(adoptedRes.ingest.originEventId.isEmpty)
        XCTAssertFalse(dismissedRes.ingest.originEventId.isEmpty)
        XCTAssertTrue(adoptedRes.watchWireJSON.contains("rem_evening_wind_down_01"))

        // 3. Watch independently ingests a morning recovery PASSIVE_OBSERVATION window and exports Gen 2 branch
        _ = try WatchHealthKeystore.prepare(explicit: watchKeystore)
        _ = try watch.ingestObservation(
            HealthWindowObservation(
                channel: "hrv",
                observedAtUtc: "2026-11-23T07:30:00Z",
                windowStartUtc: "2026-11-23T07:15:00Z",
                value: 61.5,
                minVal: 59.0,
                maxVal: 64.0,
                sampleCount: 5,
                unit: "ms_sdnn",
                motion: "resting"
            )
        )
        let watchBundle2 = tempRootURL.appendingPathComponent("relay/watch_v080_gen2_branch.chronosbundle")
        let watchGen2 = try watch.commitAndExportBundle(to: watchBundle2, peerPhonePubkey: phonePubkey)
        XCTAssertGreaterThan(watchGen2, gen1)

        // 4. iPhone Companion commutatively merges Watch Gen 2 branch without losing local clue or reminder outcomes!
        _ = try WatchHealthKeystore.prepare(explicit: phoneKeystore)
        let branchMerge = try phone.mergeWatchBundle(from: watchBundle2)
        XCTAssertTrue(branchMerge.didPerformBranchMerge)
        XCTAssertGreaterThan(branchMerge.mergedGenerationId, watchGen2)

        let postMergeSummary = try phone.analyzePersonalBaseline(nowUtcIso: "2026-11-23T08:00:00Z")
        XCTAssertFalse(postMergeSummary.recentOwnerClues.isEmpty, "Commutative branch merge must preserve iPhone local owner clue")
        let mergedHRV = try XCTUnwrap(postMergeSummary.channelShifts.first { $0.channel == "hrv" })
        XCTAssertEqual(mergedHRV.latestValue, 61.5, accuracy: 0.01, "Commutative branch merge must include new Watch recovery HRV")

        let fedHandles = try phone.exportFederatedCognitiveHandles(limit: 128)
        XCTAssertEqual(fedHandles.sdkVersion, "0.8.0")
        let policySlots = fedHandles.slots.filter { $0.topic == "health_reminder_policy" }
        XCTAssertTrue(policySlots.contains { $0.outcomeStatus == ChronosLearnOutcomeStatus.succeeded.rawValue })
        XCTAssertTrue(policySlots.contains { $0.outcomeStatus == ChronosLearnOutcomeStatus.failed.rawValue })
        XCTAssertTrue(policySlots.allSatisfy { $0.spanDimension == 256 && $0.spansZ256.count == Int($0.activeSpanCount) * 256 })

        // 5. Cross-node world × self federated co-recall with Mac (Chronos Jarvis) distinct vault session
        _ = try WatchHealthKeystore.prepare(explicit: jarvisKeystore)
        try FileManager.default.createDirectory(at: jarvisDir, withIntermediateDirectories: true)
        let jarvisMemory = try ChronosMemory(
            stateDir: jarvisDir.path,
            tier: .standard,
            capsuleFormat: .structuredAntiBleed,
            autoSave: true
        )
        defer { jarvisMemory.close() }

        _ = try jarvisMemory.remember(
            "Monday 08:30 systems architecture review requires deep morning focus; keep evening wind-down schedule protected.",
            topic: "mac_jarvis_schedule",
            source: "chronos_jarvis_mac",
            sourceKind: .ownerExplicit,
            observedAtUtc: "2026-11-23T07:45:00Z",
            observationKind: .stateHead,
            spatialScope: .domainWide
        )

        let coRecall = try phone.askFederatedQuestion(
            peerWorldMemory: jarvisMemory,
            "architecture review focus evening recovery sleep caffeine cutoff hrv",
            validAtIso: "2026-11-23T08:00:00Z",
            maxSlots: 8
        )
        XCTAssertGreaterThan(coRecall.routedSlotCount, 0)
        XCTAssertGreaterThanOrEqual(coRecall.worldSlotCount, 1, "Expected Mac Chronos Jarvis world slot in federated co-recall")
        XCTAssertGreaterThanOrEqual(coRecall.selfSlotCount, 1, "Expected Watch/iPhone Chronos Pulse self slot in federated co-recall")
        XCTAssertFalse(coRecall.capsule.isEmpty)

        let oodFederated = try phone.askFederatedQuestion(
            peerWorldMemory: jarvisMemory,
            "南极洲罗斯冰架的平均厚度是多少米？",
            validAtIso: "2026-11-23T08:00:00Z"
        )
        XCTAssertEqual(oodFederated.routedSlotCount, 0)

        // 6. Verify encrypted federated bundle relay from iPhone Companion to Mac (Chronos Jarvis X25519 pubkey)
        _ = try WatchHealthKeystore.prepare(explicit: phoneKeystore)
        let macRelayBundle = tempRootURL.appendingPathComponent("relay/iphone_to_jarvis.chronosbundle")
        let exportedMacGen = try phone.exportFederatedBundle(to: macRelayBundle, peerPubkey: jarvisPubkey)
        XCTAssertGreaterThanOrEqual(exportedMacGen, branchMerge.mergedGenerationId)

        let macImportedPulseDir = tempRootURL.appendingPathComponent("v080_jarvis_imported_pulse_peer", isDirectory: true)
        let macImportReceipt = try ChronosMemory.importBundle(
            from: macRelayBundle,
            stateDir: macImportedPulseDir,
            keystoreDir: jarvisKeystore
        )
        XCTAssertEqual(macImportReceipt.generationId, exportedMacGen)
    }
}
