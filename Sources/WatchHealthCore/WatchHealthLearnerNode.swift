// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import ChronosLearnKit
import Foundation

public extension ChronosLearnSource {
    /// Explicit `v0.8.0` alias for `CHRONOS_SOURCE_KIND_PASSIVE_OBSERVATION` (`1`),
    /// routing high-frequency wearable vitals through the zero-blocking passive telemetry shunt.
    static var passiveObservation: ChronosLearnSource { .passiveObserve }
}

/// Authoritative Apple Watch continual-learning writer node built purely on public `ChronosLearnKit` (`v0.8.0+`).
///
/// Responsibilities:
/// 1. Sub-millisecond `PASSIVE_OBSERVATION` ingestion of structured HealthKit physiological closed windows (`bio:*`) and wrist wear transitions (`device:wrist_wear`) with zero synchronous Tier-2 slow-arbitration blocking.
/// 2. Causal reinterpretation of stored personal history when owner lifestyle clues or reminder adoption/dismissal outcomes arrive (`chronos_learn_replay` & `V9SP` outcome feedback).
/// 3. Zero-raw-key portable bundle export (`exportBundle(to:peerPubkey:)`) and `256d` (`Z_256`) federated cognitive handle export for iPhone and Mac (`Chronos Jarvis`) relay.
public final class WatchHealthLearnerNode: @unchecked Sendable {
    public let memory: ChronosMemory
    public let stateDirURL: URL
    public let keystoreDirURL: URL

    private let lock = NSRecursiveLock()
    private var stepCounterValue: Int32 = 0
    private var latestClosedEpochByChannel: [String: TimeInterval] = [:]
    private var latestCommittedWear: WristWearObservation?

    public init(
        stateDirURL: URL,
        keystoreDirURL: URL? = nil,
        ownerKey: String? = nil,
        tier: ChronosLearnTier = .standard,
        v9ekPath: String? = nil
    ) throws {
        try FileManager.default.createDirectory(at: stateDirURL, withIntermediateDirectories: true)
        let resolvedKeystoreURL = try WatchHealthKeystore.prepare(
            explicit: keystoreDirURL,
            anchorDir: stateDirURL.deletingLastPathComponent()
        )
        self.stateDirURL = stateDirURL
        self.keystoreDirURL = resolvedKeystoreURL
        self.memory = try ChronosMemory(
            stateDir: stateDirURL.path,
            ownerKey: ownerKey,
            tier: tier,
            v9ekPath: v9ekPath,
            capsuleFormat: .structuredAntiBleed,
            autoSave: false
        )
        self.hydrateInMemoryIndexesFromIntrospection()
    }

    public func close() {
        memory.close()
    }

    public var currentGenerationID: Int32 {
        (try? memory.session.info().currentGenerationId) ?? 0
    }

    public var stepCounter: Int32 {
        lock.lock()
        defer { lock.unlock() }
        return stepCounterValue
    }

    /// Returns this Watch's sovereign `X25519` public key token (`chrpk1_...`) for zero-raw-key pairing.
    public static func devicePublicKey(keystoreDir: URL? = nil) throws -> String {
        let resolvedKeystoreURL = try WatchHealthKeystore.prepare(explicit: keystoreDir)
        return try ChronosMemory.devicePublicKey(keystoreDir: resolvedKeystoreURL)
    }

    /// Ingests a validated physiological window observation into `ChronosMemory`.
    @discardableResult
    public func ingestObservation(_ obs: HealthWindowObservation) throws -> ChronosLearnIngestOutcome {
        guard obs.validate() else {
            throw NSError(
                domain: "WatchHealthCore.WatchHealthLearnerNode",
                code: -22,
                userInfo: [NSLocalizedDescriptionKey: "Invalid HealthWindowObservation for channel '\(obs.channel)'"]
            )
        }
        let resolvedWindowStartUtc: String? = {
            if let explicit = obs.windowStartUtc,
               let startD = WatchHealthDateParser.parseISO8601(explicit),
               let endD = WatchHealthDateParser.parseISO8601(obs.observedAtUtc),
               startD < endD {
                return explicit
            }
            if let endD = WatchHealthDateParser.parseISO8601(obs.observedAtUtc) {
                return WatchHealthDateParser.formatUTC(endD.addingTimeInterval(-900))
            }
            return nil
        }()
        let payload = try obs.toStructuredMemoryPayload()
        let outcome = try memory.remember(
            payload,
            topic: obs.canonicalTopic,
            source: "apple_watch_hk",
            sourceKind: .passiveObservation,
            observedAtUtc: obs.observedAtUtc,
            observationKind: resolvedWindowStartUtc != nil ? .boundedWindow : .stateHead,
            spatialScope: .localFov,
            sensitivity: 1,
            validTtlSec: obs.validTtlSec,
            eventStartUtc: resolvedWindowStartUtc,
            eventEndUtc: obs.observedAtUtc,
            modality: "healthkit_json"
        )
        if let obsDate = WatchHealthDateParser.parseISO8601(obs.observedAtUtc) {
            lock.lock()
            let prev = latestClosedEpochByChannel[obs.channel] ?? 0
            if obsDate.timeIntervalSince1970 > prev {
                latestClosedEpochByChannel[obs.channel] = obsDate.timeIntervalSince1970
            }
            stepCounterValue += 1
            lock.unlock()
        }
        return outcome
    }

    /// Ingests a closed window strictly once per channel end-timestamp.
    @discardableResult
    public func ingestClosedWindowIfNew(
        _ obs: HealthWindowObservation,
        windowEndEpoch: TimeInterval
    ) throws -> (ingested: Bool, outcome: ChronosLearnIngestOutcome?) {
        lock.lock()
        let prevEnd = latestClosedEpochByChannel[obs.channel] ?? 0
        lock.unlock()
        if windowEndEpoch <= prevEnd {
            return (false, nil)
        }
        let out = try ingestObservation(obs)
        lock.lock()
        latestClosedEpochByChannel[obs.channel] = max(latestClosedEpochByChannel[obs.channel] ?? 0, windowEndEpoch)
        lock.unlock()
        return (true, out)
    }

    /// Records an optical/charger confirmed wrist wear state transition with a time-bounded TTL.
    @discardableResult
    public func ingestWearState(_ wear: WristWearObservation) throws -> ChronosLearnIngestOutcome {
        guard wear.wearState != .unknown,
              WatchHealthDateParser.parseISO8601(wear.observedAtUtc) != nil else {
            throw NSError(
                domain: "WatchHealthCore.WatchHealthLearnerNode",
                code: -22,
                userInfo: [NSLocalizedDescriptionKey: "Wear state must be onWrist, offWrist, or charging with valid ISO-8601 timestamp"]
            )
        }
        let payload = try wear.toStructuredMemoryPayload()
        let out = try memory.remember(
            payload,
            topic: "device:wrist_wear",
            source: "apple_watch_sensor",
            sourceKind: .passiveObservation,
            observedAtUtc: wear.observedAtUtc,
            observationKind: .stateHead,
            spatialScope: .localFov,
            sensitivity: 0,
            validTtlSec: wear.validTtlSec,
            modality: "wrist_wear_json"
        )
        lock.lock()
        latestCommittedWear = wear
        stepCounterValue += 1
        lock.unlock()
        return out
    }

    /// Applies an owner lifestyle clue (e.g. "stayed up until 2:30am, drank double iced americano")
    /// and triggers causal reinterpretation of stored history (`chronos_learn_replay`).
    @discardableResult
    public func applyOwnerClue(_ clue: OwnerHealthClue) throws -> ChronosLearnReplayOutcome {
        guard !clue.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              WatchHealthDateParser.parseISO8601(clue.timestampUtc) != nil else {
            throw NSError(
                domain: "WatchHealthCore.WatchHealthLearnerNode",
                code: -22,
                userInfo: [NSLocalizedDescriptionKey: "OwnerHealthClue requires non-empty text and valid ISO-8601 timestamp"]
            )
        }
        _ = try memory.remember(
            clue.text,
            topic: clue.topic.isEmpty ? "owner_health_context" : clue.topic,
            source: "iphone_owner_clue",
            sourceKind: .ownerExplicit,
            observedAtUtc: clue.timestampUtc,
            observationKind: .episodicEvent,
            spatialScope: .domainWide,
            sensitivity: 2
        )
        lock.lock()
        stepCounterValue += 1
        lock.unlock()
        return try memory.session.replay(
            clue: nil,
            nowUtcIso: clue.timestampUtc,
            phaseLevel: 2
        )
    }

    /// Persists the next encrypted generation on Watch and exports a zero-raw-key portable bundle
    /// ready for `WCSession.transferFile` to the paired iPhone or federated Mac (`Chronos Jarvis`).
    @discardableResult
    public func commitAndExportBundle(
        to bundleURL: URL,
        peerPhonePubkey: String? = nil,
        passphrase: String? = nil
    ) throws -> Int32 {
        _ = try WatchHealthKeystore.prepare(explicit: keystoreDirURL)
        let saved = try memory.save()
        try memory.exportBundle(
            to: bundleURL,
            passphrase: passphrase,
            peerPubkey: peerPhonePubkey
        )
        return saved.generationId
    }

    /// Streams a batch of high-frequency physiological windows through the `v0.8.0` `PASSIVE_OBSERVATION` fast shunt
    /// (`tier2LatentArbiterInvocations == 0`, zero synchronous slow-arbitration blocking).
    @discardableResult
    public func ingestPassiveVitalsBatch(
        _ observations: [HealthWindowObservation]
    ) throws -> [ChronosLearnIngestOutcome] {
        var outcomes: [ChronosLearnIngestOutcome] = []
        outcomes.reserveCapacity(observations.count)
        for obs in observations {
            outcomes.append(try ingestObservation(obs))
        }
        return outcomes
    }

    /// Records a health reminder adoption (`.adopted`) or dismissal (`.dismissed`) receipt for `V9SP` strategy learning.
    @discardableResult
    public func recordReminderOutcome(
        _ feedback: HealthReminderOutcomeFeedback
    ) throws -> ChronosLearnIngestOutcome {
        let trimmedSummary = feedback.actionSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !feedback.reminderID.isEmpty,
              !trimmedSummary.isEmpty,
              WatchHealthDateParser.parseISO8601(feedback.observedAtUtc) != nil else {
            throw NSError(
                domain: "WatchHealthCore.WatchHealthLearnerNode",
                code: -22,
                userInfo: [NSLocalizedDescriptionKey: "HealthReminderOutcomeFeedback requires non-empty reminderID, actionSummary, and valid ISO-8601 timestamp"]
            )
        }
        let learnStatus: ChronosLearnOutcomeStatus = (feedback.polarity == .adopted) ? .succeeded : .failed
        let outcome = try memory.session.ingestExperienceV2(
            ExperienceV2(
                source: "chronos_pulse_reminder",
                sourceKind: .ownerExplicit,
                observedAtUtc: feedback.observedAtUtc,
                topic: feedback.topic.isEmpty ? "health_reminder_policy" : feedback.topic,
                text: trimmedSummary,
                observationKind: .episodicEvent,
                spatialScope: .domainWide,
                sensitivity: 1,
                outcomeStatus: learnStatus,
                episodeId: feedback.reminderID,
                fragmentIdx: 0,
                byteSpanStart: 0,
                byteSpanEnd: UInt32(trimmedSummary.utf8.count),
                receiptSource: feedback.receiptSource.isEmpty ? "chronos_pulse_watch" : feedback.receiptSource
            )
        )
        lock.lock()
        stepCounterValue += 1
        lock.unlock()
        return outcome
    }

    /// Exports active `256d` (`Z_256`) cognitive handle vectors and bitemporal/outcome digests (zero raw vault key exposure)
    /// for cross-node federated inspection & relay to iPhone / Mac (`Chronos Jarvis`).
    public func exportFederatedCognitiveHandles(
        limit: Int = 64
    ) throws -> FederatedCognitiveHandleEnvelope {
        try WatchHealthIntrospectionDecoder.exportFederatedCognitiveHandles(
            from: memory,
            limit: limit
        )
    }

    /// Reads Tier-1 / Tier-2 epistemic telemetry (verifying zero synchronous Tier-2 blocking on `PASSIVE_OBSERVATION` streams).
    public func epistemicTelemetry(originEventId: String? = nil) throws -> ChronosLearnEpistemicTelemetry {
        try memory.session.epistemicTelemetry(originEventId: originEventId)
    }

    public func latestClosedWindowEpoch(for channel: String) -> TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        return latestClosedEpochByChannel[channel]
    }

    public func activeWearState(at nowDate: Date = Date()) -> WristWearState {
        lock.lock()
        let wear = latestCommittedWear
        lock.unlock()
        guard let wear,
              let obsDate = WatchHealthDateParser.parseISO8601(wear.observedAtUtc) else {
            return .unknown
        }
        let age = nowDate.timeIntervalSince(obsDate)
        guard age >= -5, age < Double(wear.validTtlSec) else {
            return .unknown
        }
        return wear.wearState
    }

    private func hydrateInMemoryIndexesFromIntrospection() {
        let records = WatchHealthIntrospectionDecoder.extractRecords(from: memory, limit: 256)
        lock.lock()
        defer { lock.unlock() }
        stepCounterValue = Int32(records.count)
        for rec in records {
            if rec.topic == "device:wrist_wear",
               let data = rec.text.data(using: .utf8),
               let wear = try? JSONDecoder().decode(WristWearObservation.self, from: data) {
                if let cur = latestCommittedWear,
                   let dCur = WatchHealthDateParser.parseISO8601(cur.observedAtUtc),
                   let dNew = WatchHealthDateParser.parseISO8601(wear.observedAtUtc),
                   dNew < dCur {
                    continue
                }
                latestCommittedWear = wear
            } else if rec.topic.hasPrefix("bio:"),
                      let data = rec.text.data(using: .utf8),
                      let obs = try? JSONDecoder().decode(HealthWindowObservation.self, from: data),
                      let dObs = WatchHealthDateParser.parseISO8601(obs.observedAtUtc) {
                let prev = latestClosedEpochByChannel[obs.channel] ?? 0
                if dObs.timeIntervalSince1970 > prev {
                    latestClosedEpochByChannel[obs.channel] = dObs.timeIntervalSince1970
                }
            }
        }
    }
}
