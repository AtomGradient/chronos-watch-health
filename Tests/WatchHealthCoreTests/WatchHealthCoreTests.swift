// SPDX-License-Identifier: Apache-2.0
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
}
