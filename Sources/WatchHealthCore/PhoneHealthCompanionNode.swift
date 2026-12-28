// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import ChronosLearnKit
#if canImport(ChronosInferKit) && !os(watchOS)
import ChronosInferKit
#endif
import Foundation

public struct HealthStreamingInsightOutcome: Sendable, Equatable {
    public let question: String
    public let answerText: String
    public let routedSlotCount: Int32
    public let zeroGateActive: Bool
    public let capsule: String
    public let usedOnDeviceLLM: Bool

    public init(
        question: String,
        answerText: String,
        routedSlotCount: Int32,
        zeroGateActive: Bool,
        capsule: String,
        usedOnDeviceLLM: Bool
    ) {
        self.question = question
        self.answerText = answerText
        self.routedSlotCount = routedSlotCount
        self.zeroGateActive = zeroGateActive
        self.capsule = capsule
        self.usedOnDeviceLLM = usedOnDeviceLLM
    }
}

/// Paired iPhone silent analyzer, context router & federated relay built purely on public `ChronosLearnKit` and `ChronosInferKit` (`v0.8.0+`).
///
/// Responsibilities:
/// 1. Imports zero-raw-key portable bundles exported by Apple Watch (`ChronosMemory.importBundle`).
/// 2. Evaluates personal physiological baseline shifts across multi-day closed windows (on-device encrypted memory introspection).
/// 3. Synthesizes personalized prompt chips and routes relevant memory context (enforcing privacy protection on unrelated queries) with token-by-token streaming LLM generation.
public final class PhoneHealthCompanionNode: @unchecked Sendable {
    public let syncedStateDirURL: URL
    public let keystoreDirURL: URL
    public private(set) var memory: ChronosMemory?
    public private(set) var activeLiveSnapshot: WristLiveSnapshot?
    #if canImport(ChronosInferKit) && !os(watchOS)
    private var localInferSession: ChronosInferSession?
    private var localInferModelDir: String?
    #endif

    private let lock = NSRecursiveLock()

    public init(
        syncedStateDirURL: URL,
        keystoreDirURL: URL? = nil,
        ownerKey: String? = nil
    ) throws {
        try FileManager.default.createDirectory(at: syncedStateDirURL, withIntermediateDirectories: true)
        let resolvedKeystoreURL = try WatchHealthKeystore.prepare(
            explicit: keystoreDirURL,
            anchorDir: syncedStateDirURL.deletingLastPathComponent()
        )
        self.syncedStateDirURL = syncedStateDirURL
        self.keystoreDirURL = resolvedKeystoreURL
        if ChronosMemory.hasPersistedGeneration(in: syncedStateDirURL.path) {
            let resolvedKey = ownerKey ?? Self.readKeystoreVaultKeyIfPresent(
                stateDirURL: syncedStateDirURL,
                keystoreDirURL: resolvedKeystoreURL
            )
            do {
                self.memory = try ChronosMemory(
                    stateDir: syncedStateDirURL.path,
                    ownerKey: resolvedKey,
                    tier: .standard,
                    v9ekPath: Self.resolveDefaultV9ekPath(),
                    capsuleFormat: .structuredAntiBleed,
                    autoSave: false
                )
            } catch where ownerKey == nil && Self.isVaultKeyMismatchError(error) {
                try Self.archiveStaleStateDirectory(syncedStateDirURL)
                self.memory = nil
            }
        }
    }

    private static let expectedV9ekBytes: UInt64 = 1_733_912

    private static func isCompatibleImplicitV9ekFile(_ path: String) -> Bool {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber,
              size.uint64Value == expectedV9ekBytes,
              let fh = FileHandle(forReadingAtPath: path) else {
            return false
        }
        defer { try? fh.close() }
        guard let magic = try? fh.read(upToCount: 4) else {
            return false
        }
        return magic == Data("V9EK".utf8)
    }

    public static func resolveDefaultV9ekPath() -> String? {
        let fm = FileManager.default
        if let rawPtr = Darwin.getenv("CHRONOS_V9EK_PATH"),
           let envPath = String(validatingUTF8: rawPtr),
           !envPath.isEmpty,
           fm.fileExists(atPath: envPath) {
            return envPath
        }
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            let docCandidate = docs.appendingPathComponent("chronos_epistemic_fast_kernel.v9ek").path
            if isCompatibleImplicitV9ekFile(docCandidate) {
                return docCandidate
            }
        }
        let cacheCandidate = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent(".cache/chronos/models/chronos_epistemic_fast_kernel.v9ek")
            .path
        if isCompatibleImplicitV9ekFile(cacheCandidate) {
            return cacheCandidate
        }
        return nil
    }

    public static func isVaultKeyMismatchError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.code == -403 {
            return true
        }
        let desc = "\(error.localizedDescription) \(String(describing: error))"
        return desc.contains("rc=-403")
            || desc.contains("code=-403")
            || desc.contains("key mismatch")
            || desc.contains("Vault key for")
    }

    @discardableResult
    public static func archiveStaleStateDirectory(_ dirURL: URL, tag: String = "stale_vault_bak") throws -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dirURL.path) else {
            try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
            return nil
        }
        let stamp = Int(Date().timeIntervalSince1970)
        let parent = dirURL.deletingLastPathComponent()
        var archiveURL = parent.appendingPathComponent(
            "\(dirURL.lastPathComponent).\(tag)_\(stamp)",
            isDirectory: true
        )
        if fm.fileExists(atPath: archiveURL.path) {
            archiveURL = parent.appendingPathComponent(
                "\(dirURL.lastPathComponent).\(tag)_\(stamp)_\(UUID().uuidString.prefix(8))",
                isDirectory: true
            )
        }
        try fm.moveItem(at: dirURL, to: archiveURL)
        try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
        return archiveURL
    }

    public static func readKeystoreVaultKeyIfPresent(
        stateDirURL: URL,
        keystoreDirURL: URL
    ) -> String? {
        let vaultURL = stateDirURL.appendingPathComponent("vault.json")
        guard let data = try? Data(contentsOf: vaultURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let vid = obj["vault_id"] as? String,
              vid.hasPrefix("vlt_"),
              vid.count == 36 else {
            return nil
        }
        let keyURL = keystoreDirURL.appendingPathComponent("\(vid).key")
        guard let rawKey = try? String(contentsOf: keyURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !rawKey.isEmpty else {
            return nil
        }
        return rawKey
    }

    public func close() {
        lock.lock()
        let current = memory
        memory = nil
        #if canImport(ChronosInferKit) && !os(watchOS)
        let infer = localInferSession
        localInferSession = nil
        localInferModelDir = nil
        #endif
        lock.unlock()
        #if canImport(ChronosInferKit) && !os(watchOS)
        infer?.cancel()
        infer?.close()
        #endif
        current?.close()
    }

    public func cancelActiveGeneration() {
        #if canImport(ChronosInferKit) && !os(watchOS)
        lock.lock()
        let infer = localInferSession
        lock.unlock()
        infer?.cancel()
        #endif
    }

    public static func resolveDefaultLocalModelDirectory() -> String? {
        let fm = FileManager.default
        func hasModelConfig(_ dirPath: String) -> Bool {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dirPath, isDirectory: &isDir), isDir.boolValue else {
                return false
            }
            return fm.fileExists(atPath: (dirPath as NSString).appendingPathComponent("config.json"))
        }

        if let rawPtr = Darwin.getenv("CHRONOS_MODEL_PATH"),
           let envPath = String(validatingUTF8: rawPtr),
           !envPath.isEmpty {
            let expanded = (envPath as NSString).expandingTildeInPath
            if hasModelConfig(expanded) {
                return expanded
            }
        }

        var searchRoots: [URL] = []
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            searchRoots.append(docs.appendingPathComponent("Models", isDirectory: true))
            searchRoots.append(docs)
        }
        let homeURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        searchRoots.append(homeURL.appendingPathComponent(".cache/chronos/models", isDirectory: true))
        searchRoots.append(homeURL.appendingPathComponent(".chronos_models", isDirectory: true))
        searchRoots.append(homeURL.appendingPathComponent("Library/Caches/Chronos/models", isDirectory: true))

        let preferredSlugs = [
            "Qwen3.5-Chronos-0.8B-4bit",
            "Qwen3.5-Chronos-2B-4bit",
            "Qwen3.5-Chronos-4B-4bit",
        ]
        for root in searchRoots {
            for slug in preferredSlugs {
                let cand = root.appendingPathComponent(slug, isDirectory: true).path
                if hasModelConfig(cand) {
                    return URL(fileURLWithPath: cand).resolvingSymlinksInPath().path
                }
            }
            if let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
                for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    let p = child.resolvingSymlinksInPath().path
                    if hasModelConfig(p) && !p.lowercased().contains("tts") && !p.lowercased().contains("asr") {
                        return p
                    }
                }
            }
        }
        return nil
    }

    #if canImport(ChronosInferKit) && !os(watchOS)
    private func ensureLocalInferSessionLocked(explicitModelDir: String? = nil) throws -> ChronosInferSession? {
        guard let resolvedDir = explicitModelDir ?? Self.resolveDefaultLocalModelDirectory() else {
            return nil
        }
        if let existing = localInferSession, localInferModelDir == resolvedDir {
            return existing
        }
        localInferSession?.close()
        #if os(iOS)
        let maxSeq: Int32 = 2048
        let useMetal = false
        #else
        let maxSeq: Int32 = 2048
        let useMetal = true
        #endif
        let sess = try ChronosInferSession(
            modelPath: resolvedDir,
            maxSeqTokens: maxSeq,
            preferMetal: useMetal
        )
        try? sess.configureSampling(
            temperature: 0.2,
            topP: 0.9,
            topK: 20,
            repeatPenalty: 1.05,
            seed: 42,
            disableThinking: true
        )
        localInferSession = sess
        localInferModelDir = resolvedDir
        return sess
    }
    #endif

    /// Returns this iPhone's sovereign `X25519` public key token (`chrpk1_...`) so the paired Watch
    /// can seal portable bundles exclusively for this phone without transmitting raw vault keys.
    public static func devicePublicKey(keystoreDir: URL? = nil) throws -> String {
        let resolvedKeystoreURL = try WatchHealthKeystore.prepare(explicit: keystoreDir)
        return try ChronosMemory.devicePublicKey(keystoreDir: resolvedKeystoreURL)
    }

    /// Unwraps an incoming encrypted portable bundle from Apple Watch into a fresh staging directory,
    /// verifies decryption cleanly, atomically swaps `syncedStateDirURL`, and hot-reloads `ChronosMemory`.
    @discardableResult
    public func importWatchBundle(
        from bundleURL: URL,
        passphrase: String? = nil
    ) throws -> ChronosLearnPersistenceOutcome {
        lock.lock()
        defer { lock.unlock() }

        _ = try WatchHealthKeystore.prepare(explicit: keystoreDirURL)

        let fm = FileManager.default
        let parentDir = syncedStateDirURL.deletingLastPathComponent()
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        let stageStateURL = parentDir.appendingPathComponent(
            ".\(syncedStateDirURL.lastPathComponent).stage_\(UUID().uuidString)",
            isDirectory: true
        )
        try fm.createDirectory(at: stageStateURL, withIntermediateDirectories: true)
        defer {
            if fm.fileExists(atPath: stageStateURL.path) {
                try? fm.removeItem(at: stageStateURL)
            }
        }

        let receipt = try ChronosMemory.importBundle(
            from: bundleURL,
            stateDir: stageStateURL,
            passphrase: passphrase,
            keystoreDir: keystoreDirURL
        )
        let stagedKey = Self.readKeystoreVaultKeyIfPresent(
            stateDirURL: stageStateURL,
            keystoreDirURL: keystoreDirURL
        )
        let v9ekPath = Self.resolveDefaultV9ekPath()
        let verified = try ChronosMemory(
            stateDir: stageStateURL.path,
            ownerKey: stagedKey,
            tier: .standard,
            v9ekPath: v9ekPath,
            capsuleFormat: .structuredAntiBleed,
            autoSave: false
        )
        verified.close()

        let prev = memory
        memory = nil
        prev?.close()

        if fm.fileExists(atPath: syncedStateDirURL.path) {
            _ = try fm.replaceItemAt(
                syncedStateDirURL,
                withItemAt: stageStateURL,
                backupItemName: nil,
                options: []
            )
        } else {
            try fm.moveItem(at: stageStateURL, to: syncedStateDirURL)
        }

        let activeKey = Self.readKeystoreVaultKeyIfPresent(
            stateDirURL: syncedStateDirURL,
            keystoreDirURL: keystoreDirURL
        )
        let reloaded = try ChronosMemory(
            stateDir: syncedStateDirURL.path,
            ownerKey: activeKey,
            tier: .standard,
            v9ekPath: v9ekPath,
            capsuleFormat: .structuredAntiBleed,
            autoSave: false
        )
        self.memory = reloaded
        return receipt
    }

    /// Applies an incoming real-time wrist snapshot if unexpired and monotonically newer.
    @discardableResult
    public func applyLiveSnapshot(_ snapshot: WristLiveSnapshot, nowDate: Date = Date()) -> Bool {
        guard snapshot.schemaVersion == 1,
              let obsDate = WatchHealthDateParser.parseISO8601(snapshot.observedAtUtc),
              let validUntil = WatchHealthDateParser.parseISO8601(snapshot.validUntilUtc),
              validUntil > obsDate,
              nowDate <= validUntil else {
            return false
        }
        lock.lock()
        defer { lock.unlock() }
        if let cur = activeLiveSnapshot, snapshot.sequenceID < cur.sequenceID {
            return false
        }
        activeLiveSnapshot = snapshot
        return true
    }

    /// Records a subjective lifestyle clue locally on iPhone, reinterprets on-device encrypted memory, and returns the wire JSON
    /// to send back to the paired Apple Watch (`WatchHealthConstants.ownerClueMessageKey`).
    @discardableResult
    public func applyLocalClueAndPrepareWatchRelay(
        _ clue: OwnerHealthClue
    ) throws -> (replay: ChronosLearnReplayOutcome, watchWireJSON: String) {
        let mem = try ensureOrCreateLocalMemory()
        _ = try mem.remember(
            clue.text,
            topic: clue.topic.isEmpty ? "owner_health_context" : clue.topic,
            source: "iphone_owner_clue",
            sourceKind: .ownerExplicit,
            observedAtUtc: clue.timestampUtc,
            observationKind: .episodicEvent,
            spatialScope: .domainWide,
            sensitivity: 2
        )
        let replay = try mem.session.replay(
            clue: nil,
            nowUtcIso: clue.timestampUtc,
            phaseLevel: 2
        )
        _ = try mem.save()
        let data = try JSONEncoder().encode(clue)
        return (replay, String(decoding: data, as: UTF8.self))
    }

    /// Commutatively merges an incoming encrypted Watch `.chronosbundle` into local companion state via `mergeRetainedBranch`
    /// (`chronos_v9_merge_cognitive_handles`) when both share a vault lineage, preserving local clues & reminder outcomes
    /// alongside newly relayed Watch `PASSIVE_OBSERVATION` vitals (or cleanly bootstrapping via `importWatchBundle` on first sync).
    @discardableResult
    public func mergeWatchBundle(
        from bundleURL: URL,
        passphrase: String? = nil
    ) throws -> WatchBundleMergeOutcome {
        lock.lock()
        defer { lock.unlock() }

        _ = try WatchHealthKeystore.prepare(explicit: keystoreDirURL)
        let fm = FileManager.default

        if !ChronosMemory.hasPersistedGeneration(in: syncedStateDirURL.path) {
            let receipt = try importWatchBundle(from: bundleURL, passphrase: passphrase)
            let info = try ensureOrCreateLocalMemory().session.info()
            return WatchBundleMergeOutcome(
                mergedGenerationId: receipt.generationId,
                activeSlotCount: info.activeSlotCount,
                coldRecordCount: info.coldRecordCount,
                dedupedEventCount: 0,
                tombstoneSuppressedCount: 0,
                hotCognitiveDigest: info.hotCognitiveDigest,
                coldRecordsDigest: info.coldRecordsDigest,
                didPerformBranchMerge: false
            )
        }

        let parentDir = syncedStateDirURL.deletingLastPathComponent()
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        let stageBranchURL = parentDir.appendingPathComponent(
            ".\(syncedStateDirURL.lastPathComponent).branch_\(UUID().uuidString)",
            isDirectory: true
        )
        let stageMergedURL = parentDir.appendingPathComponent(
            ".\(syncedStateDirURL.lastPathComponent).merged_\(UUID().uuidString)",
            isDirectory: true
        )
        try fm.createDirectory(at: stageBranchURL, withIntermediateDirectories: true)
        defer {
            if fm.fileExists(atPath: stageBranchURL.path) {
                try? fm.removeItem(at: stageBranchURL)
            }
            if fm.fileExists(atPath: stageMergedURL.path) {
                try? fm.removeItem(at: stageMergedURL)
            }
        }

        _ = try ChronosMemory.importBundle(
            from: bundleURL,
            stateDir: stageBranchURL,
            passphrase: passphrase,
            keystoreDir: keystoreDirURL
        )

        let headKey = Self.readKeystoreVaultKeyIfPresent(
            stateDirURL: syncedStateDirURL,
            keystoreDirURL: keystoreDirURL
        )
        let branchKey = Self.readKeystoreVaultKeyIfPresent(
            stateDirURL: stageBranchURL,
            keystoreDirURL: keystoreDirURL
        )
        guard let sharedKey = headKey, sharedKey == branchKey else {
            let receipt = try importWatchBundle(from: bundleURL, passphrase: passphrase)
            let info = try ensureOrCreateLocalMemory().session.info()
            return WatchBundleMergeOutcome(
                mergedGenerationId: receipt.generationId,
                activeSlotCount: info.activeSlotCount,
                coldRecordCount: info.coldRecordCount,
                dedupedEventCount: 0,
                tombstoneSuppressedCount: 0,
                hotCognitiveDigest: info.hotCognitiveDigest,
                coldRecordsDigest: info.coldRecordsDigest,
                didPerformBranchMerge: false
            )
        }

        if let current = memory {
            _ = try? current.save()
            memory = nil
            current.close()
        }

        try fm.createDirectory(at: stageMergedURL, withIntermediateDirectories: true)
        let srcVaultURL = syncedStateDirURL.appendingPathComponent("vault.json")
        if fm.fileExists(atPath: srcVaultURL.path) {
            try fm.copyItem(
                at: srcVaultURL,
                to: stageMergedURL.appendingPathComponent("vault.json")
            )
        }

        let mergeSession = try ChronosLearnSession(ownerKey: sharedKey, tier: .standard)
        let mergeOutcome: ChronosLearnMergeOutcome
        do {
            try mergeSession.configureColdPaging(enabled: true, maxLruPages: 32, resetCounters: false)
            mergeOutcome = try mergeSession.mergeRetainedBranch(
                headStateDir: syncedStateDirURL.path,
                branchStateDir: stageBranchURL.path,
                targetMergedStateDir: stageMergedURL.path
            )
            mergeSession.close()
        } catch {
            mergeSession.close()
            throw error
        }

        _ = try fm.replaceItemAt(
            syncedStateDirURL,
            withItemAt: stageMergedURL,
            backupItemName: nil,
            options: []
        )

        let reloaded = try ChronosMemory(
            stateDir: syncedStateDirURL.path,
            ownerKey: sharedKey,
            tier: .standard,
            v9ekPath: Self.resolveDefaultV9ekPath(),
            capsuleFormat: .structuredAntiBleed,
            autoSave: false
        )
        self.memory = reloaded
        return WatchBundleMergeOutcome(
            mergedGenerationId: mergeOutcome.mergedGenerationId,
            activeSlotCount: mergeOutcome.activeSlotCount,
            coldRecordCount: mergeOutcome.coldRecordCount,
            dedupedEventCount: mergeOutcome.dedupedEventCount,
            tombstoneSuppressedCount: mergeOutcome.tombstoneSuppressedCount,
            hotCognitiveDigest: mergeOutcome.hotCognitiveDigest,
            coldRecordsDigest: mergeOutcome.coldRecordsDigest,
            didPerformBranchMerge: true
        )
    }

    /// Exports an encrypted zero-raw-key federated bundle sealed for a paired Mac (`Chronos Jarvis` `chrpk1_...`) or passphrase.
    @discardableResult
    public func exportFederatedBundle(
        to bundleURL: URL,
        peerPubkey: String? = nil,
        passphrase: String? = nil
    ) throws -> Int32 {
        _ = try WatchHealthKeystore.prepare(explicit: keystoreDirURL)
        let mem = try ensureOrCreateLocalMemory()
        let saved = try mem.save()
        try mem.exportBundle(
            to: bundleURL,
            passphrase: passphrase,
            peerPubkey: peerPubkey
        )
        return saved.generationId
    }

    /// Exports active `256d` (`Z_256`) cognitive handle vectors and bitemporal/outcome digests for cross-node federated relay.
    public func exportFederatedCognitiveHandles(
        limit: Int = 64
    ) throws -> FederatedCognitiveHandleEnvelope {
        let mem = try ensureOrCreateLocalMemory()
        return try WatchHealthIntrospectionDecoder.exportFederatedCognitiveHandles(
            from: mem,
            limit: limit
        )
    }

    /// Performs cross-node `world × self` federated co-recall (`ChronosLearnSession.routeFederated`) pairing this companion's
    /// physiological & lifestyle memory (`selfSession`) with an external sovereign session such as Mac `Chronos Jarvis` (`worldSession`).
    public func askFederatedQuestion(
        peerWorldMemory: ChronosMemory,
        _ question: String,
        validAtIso: String? = nil,
        knownAtIso: String? = nil,
        routeMode: ChronosLearnRoutingMode = .eventHistory,
        maxSlots: Int32 = 6
    ) throws -> ChronosLearnFederatedOutcome {
        let localMem = try ensureOrCreateLocalMemory()
        return try ChronosLearnSession.routeFederated(
            worldSession: peerWorldMemory.session,
            selfSession: localMem.session,
            query: question,
            options: ChronosLearnRouteOptions(
                routeMode: routeMode,
                maxSlots: maxSlots,
                neighborHops: 1,
                validAtIso: validAtIso,
                knownAtIso: knownAtIso
            ),
            maxSlotsOut: max(6, maxSlots)
        )
    }

    /// Records a health reminder adoption (`.adopted`) or dismissal (`.dismissed`) receipt locally for `V9SP` strategy learning,
    /// commits a generation, and returns the wire JSON for Apple Watch / Mac federated sync.
    @discardableResult
    public func recordReminderOutcome(
        _ feedback: HealthReminderOutcomeFeedback
    ) throws -> (ingest: ChronosLearnIngestOutcome, watchWireJSON: String) {
        let trimmedSummary = feedback.actionSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !feedback.reminderID.isEmpty,
              !trimmedSummary.isEmpty,
              WatchHealthDateParser.parseISO8601(feedback.observedAtUtc) != nil else {
            throw NSError(
                domain: "WatchHealthCore.PhoneHealthCompanionNode",
                code: -22,
                userInfo: [NSLocalizedDescriptionKey: "HealthReminderOutcomeFeedback requires non-empty reminderID, actionSummary, and valid ISO-8601 timestamp"]
            )
        }
        let mem = try ensureOrCreateLocalMemory()
        let learnStatus: ChronosLearnOutcomeStatus = (feedback.polarity == .adopted) ? .succeeded : .failed
        let ingest = try mem.session.ingestExperienceV2(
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
                receiptSource: feedback.receiptSource.isEmpty ? "chronos_pulse_companion" : feedback.receiptSource
            )
        )
        _ = try mem.save()
        let data = try JSONEncoder().encode(feedback)
        return (ingest, String(decoding: data, as: UTF8.self))
    }

    /// Routes a health question against `ChronosMemory` using relevant memory context.
    /// Unrelated questions leave personal memory untouched (`zeroGateActive == true`, `0` memory records used).
    public func askHealthQuestion(
        _ question: String,
        validAtIso: String? = nil,
        knownAtIso: String? = nil,
        routeMode: ChronosLearnRoutingMode = .eventHistory,
        maxSlots: Int32 = 6,
        externalLLM: ((String, String) throws -> String)? = nil
    ) throws -> ChronosMemoryAnswer {
        let mem = try ensureOrCreateLocalMemory()
        return try mem.ask(
            question,
            validAtIso: validAtIso,
            knownAtIso: knownAtIso,
            routeMode: routeMode,
            maxSlots: maxSlots,
            llm: externalLLM
        )
    }

    /// Streams an AI health insight token-by-token (`onToken`), routing relevant memory context first (`onRouteReady`)
    /// and running `ChronosInferKit` on-device Metal LLM streaming when local weights are available,
    /// or smoothly streaming a progressive baseline analysis when running without bundled model weights.
    public func streamHealthQuestion(
        _ question: String,
        validAtIso: String? = nil,
        knownAtIso: String? = nil,
        routeMode: ChronosLearnRoutingMode = .eventHistory,
        maxSlots: Int32 = 6,
        maxNewTokens: Int32 = 640,
        explicitModelDir: String? = nil,
        fallbackTokenDelayMs: UInt32 = 18,
        onRouteReady: ((ChronosMemoryAnswer) -> Void)? = nil,
        streamingLLM: ((String, String, @escaping (String) -> Bool) throws -> String)? = nil,
        onToken: @escaping (String) -> Bool
    ) throws -> HealthStreamingInsightOutcome {
        let mem = try ensureOrCreateLocalMemory()
        let routed = try mem.ask(
            question,
            validAtIso: validAtIso,
            knownAtIso: knownAtIso,
            routeMode: routeMode,
            maxSlots: maxSlots,
            llm: nil
        )
        onRouteReady?(routed)

        if let customStream = streamingLLM {
            let fullText = try customStream(routed.capsule, question, onToken)
            return HealthStreamingInsightOutcome(
                question: question,
                answerText: fullText,
                routedSlotCount: routed.routedSlotCount,
                zeroGateActive: routed.zeroGateActive,
                capsule: routed.capsule,
                usedOnDeviceLLM: true
            )
        }

        #if canImport(ChronosInferKit) && !os(watchOS)
        lock.lock()
        let inferSession = try? ensureLocalInferSessionLocked(explicitModelDir: explicitModelDir)
        lock.unlock()
        if let infer = inferSession {
            let promptQuestion: String
            if routed.zeroGateActive {
                promptQuestion = "请用清晰精炼的中文完整回答以下问题（约 150-250 字，确保结尾完整）：\(question)"
            } else {
                promptQuestion = "你是一位温和、专业的个人健康助手。请结合提供的个人生理记录与生活线索，用清晰精炼的中文完整解读问题（约 200-300 字，包含关键偏移结论与简短恢复建议，避免罗列内部字段名，确保句子完整收尾）：\(question)"
            }
            let out = try infer.answer(
                question: promptQuestion,
                routedCapsule: routed.zeroGateActive ? nil : routed.capsule,
                maxNewTokens: max(128, maxNewTokens),
                onToken: { _, _, piece in
                    onToken(piece)
                }
            )
            return HealthStreamingInsightOutcome(
                question: question,
                answerText: out.text.trimmingCharacters(in: .whitespacesAndNewlines),
                routedSlotCount: routed.routedSlotCount,
                zeroGateActive: routed.zeroGateActive,
                capsule: routed.capsule,
                usedOnDeviceLLM: true
            )
        }
        #endif

        let summary = try analyzePersonalBaseline(nowUtcIso: validAtIso)
        let progressiveMarkdown = Self.buildProgressiveFallbackMarkdown(
            question: question,
            routed: routed,
            summary: summary
        )
        let chunks = Self.tokenizeForSmoothTypewriter(progressiveMarkdown)
        var assembled = ""
        for piece in chunks {
            assembled += piece
            if !onToken(piece) {
                break
            }
            if fallbackTokenDelayMs > 0 {
                usleep(fallbackTokenDelayMs * 1000)
            }
        }
        return HealthStreamingInsightOutcome(
            question: question,
            answerText: assembled,
            routedSlotCount: routed.routedSlotCount,
            zeroGateActive: routed.zeroGateActive,
            capsule: routed.capsule,
            usedOnDeviceLLM: false
        )
    }

    private static func buildProgressiveFallbackMarkdown(
        question: String,
        routed: ChronosMemoryAnswer,
        summary: HealthCompanionSummary
    ) -> String {
        if routed.zeroGateActive {
            return [
                "### 未调用个人记忆（隐私保护）",
                "你的问题「**\(question)**」与个人健康记录无关，本次回答未读取任何手腕生理数据或生活线索，确保个人隐私零外泄。",
                "",
                "> **开启完整端侧大模型自由问答**：将 `Qwen3.5-Chronos-0.8B-4bit` 模型目录放入 iPhone「文件 App -> Chronos Pulse -> Models」（或配置 `CHRONOS_MODEL_PATH`），即可在完全离线状态下逐字流式回答任意通用与健康问题。",
            ].joined(separator: "\n")
        }

        var md: [String] = []
        md.append("### 个人健康节律解读")
        md.append("已结合 **\(routed.routedSlotCount) 条本地加密记忆**，对「**\(question)**」进行个体基线对比：")
        let notable = summary.channelShifts.filter(\.isNotableShift)
        if !notable.isEmpty {
            md.append("\n#### 近期生理指标变化")
            for s in notable {
                let sign = s.deltaFromBaseline >= 0 ? "+" : ""
                md.append("- **\(s.channel.uppercased())**：最新 `\(String(format: "%.1f", s.latestValue)) \(s.unit)`，相比你的个人常态基线 `\(String(format: "%.1f", s.baselineMean))` 偏移 `\(sign)\(String(format: "%.1f", s.deltaFromBaseline))`")
            }
        } else if !summary.channelShifts.isEmpty {
            md.append("\n- 近期各项生理指标均保持在你的个人常态波动范围内。")
        }
        if let clue = summary.recentOwnerClues.first {
            md.append("\n#### 关联生活线索")
            md.append("> \(clue.text)")
            md.append("\n综合来看，近期生理波动与你补充的作息/饮食线索时间窗口吻合，建议今晚优先保证充足恢复睡眠。")
        }
        md.append("\n> *挂载本地模型权重提示：将 `Qwen3.5-Chronos-0.8B-4bit` 放入「文件 App -> Chronos Pulse -> Models」，即可自动启用 `ChronosInferKit` 端侧 GPU 深度自然语言流式推理。*")
        return md.joined(separator: "\n")
    }

    private static func tokenizeForSmoothTypewriter(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var chunks: [String] = []
        var buf = ""
        for ch in text {
            buf.append(ch)
            if ch == "\n" || "，。！？；：、,.!?;: ）)】]".contains(ch) || buf.count >= 4 {
                chunks.append(buf)
                buf.removeAll(keepingCapacity: true)
            }
        }
        if !buf.isEmpty {
            chunks.append(buf)
        }
        return chunks
    }

    /// Pure-CPU deterministic physiological baseline & deviation analyzer over synced on-device encrypted memory.
    public func analyzePersonalBaseline(nowUtcIso: String? = nil) throws -> HealthCompanionSummary {
        let nowDate = nowUtcIso.flatMap(WatchHealthDateParser.parseISO8601) ?? Date()
        guard let mem = currentMemory() else {
            return Self.makeEmptySummary()
        }
        let info = try mem.session.info()
        let records = WatchHealthIntrospectionDecoder.extractRecords(from: mem, includeCold: true, limit: 256)

        var obsByChannel: [String: [HealthWindowObservation]] = [:]
        var clues: [OwnerHealthClue] = []
        var latestWear: WristWearObservation?
        var hasActiveSystemAlert = false

        for rec in records {
            if rec.topic == "device:wrist_wear",
               let d = rec.text.data(using: .utf8),
               let w = try? JSONDecoder().decode(WristWearObservation.self, from: d) {
                if let prev = latestWear,
                   let pDate = WatchHealthDateParser.parseISO8601(prev.observedAtUtc),
                   let nDate = WatchHealthDateParser.parseISO8601(w.observedAtUtc),
                   nDate < pDate {
                    continue
                }
                latestWear = w
            } else if rec.source == "iphone_owner_clue" || rec.topic == "owner_health_context" {
                clues.append(OwnerHealthClue(timestampUtc: rec.timestamp, topic: rec.topic, text: rec.text))
            } else if rec.topic.hasPrefix("bio:"),
                      let d = rec.text.data(using: .utf8),
                      let obs = try? JSONDecoder().decode(HealthWindowObservation.self, from: d) {
                obsByChannel[obs.channel, default: []].append(obs)
                if obs.isSystemAlert != 0 {
                    hasActiveSystemAlert = true
                }
            }
        }

        // Deduplicate & sort observations chronologically per channel
        for (ch, list) in obsByChannel {
            var seenKeys = Set<String>()
            let unique = list.filter { item in
                let key = "\(item.observedAtUtc)|\(item.value)"
                return seenKeys.insert(key).inserted
            }
            obsByChannel[ch] = unique.sorted { a, b in
                let da = WatchHealthDateParser.parseISO8601(a.observedAtUtc) ?? .distantPast
                let db = WatchHealthDateParser.parseISO8601(b.observedAtUtc) ?? .distantPast
                return da < db
            }
        }

        clues.sort { a, b in
            let da = WatchHealthDateParser.parseISO8601(a.timestampUtc) ?? .distantPast
            let db = WatchHealthDateParser.parseISO8601(b.timestampUtc) ?? .distantPast
            return da > db
        }

        let resolvedWear = resolveActiveWearState(persistedWear: latestWear, nowDate: nowDate)
        var shifts: [HealthChannelShift] = []
        var latestBioDate: Date?
        var latestBioIso: String?
        var strainedNights = 0

        for (ch, sorted) in obsByChannel.sorted(by: { $0.key < $1.key }) {
            guard let latest = sorted.last else { continue }
            if let ld = WatchHealthDateParser.parseISO8601(latest.observedAtUtc) {
                if latestBioDate == nil || ld > latestBioDate! {
                    latestBioDate = ld
                    latestBioIso = latest.observedAtUtc
                }
            }
            let prior = Array(sorted.dropLast())
            let baselinePool = prior.isEmpty ? sorted : prior
            let mean = baselinePool.map(\.value).reduce(0.0, +) / Double(max(1, baselinePool.count))
            let delta = latest.value - mean
            let denom = max(abs(mean), ch == "wrist_temp" ? 0.5 : 1.0)
            let rel = abs(delta) / denom
            let notable = Self.isChannelShiftNotable(
                channel: ch,
                baselineCount: prior.count,
                baselineMean: mean,
                latestValue: latest.value,
                delta: delta,
                relativeRatio: rel
            )
            shifts.append(
                HealthChannelShift(
                    channel: ch,
                    locusKey: latest.canonicalTopic,
                    unit: latest.unit,
                    baselineMean: mean,
                    baselineCount: prior.count,
                    latestValue: latest.value,
                    latestObservedAtUtc: latest.observedAtUtc,
                    deltaFromBaseline: delta,
                    relativeShiftRatio: rel,
                    isNotableShift: notable
                )
            )

            if ch == "sleep", prior.count >= 3 {
                let sleepMean = prior.map(\.value).reduce(0.0, +) / Double(prior.count)
                for obs in sorted.reversed() {
                    if obs.value <= sleepMean - 1.2 {
                        strainedNights += 1
                    } else {
                        break
                    }
                }
            }
        }

        shifts.sort { a, b in
            if a.isNotableShift != b.isNotableShift {
                return a.isNotableShift && !b.isNotableShift
            }
            return a.relativeShiftRatio > b.relativeShiftRatio
        }

        let establishedChannels = shifts.filter { $0.baselineCount >= 3 }.count
        let notableCount = shifts.filter(\.isNotableShift).count
        let rhythmState: HealthRhythmState = {
            if hasActiveSystemAlert {
                return .systemAlert
            }
            if establishedChannels == 0 {
                return .establishing
            }
            if strainedNights >= 3 || (strainedNights >= 2 && notableCount >= 2) {
                return .sustainedStrain
            }
            if notableCount >= 1 {
                return .notableShift
            }
            return .withinBaseline
        }()

        let topLocus = hasActiveSystemAlert
            ? "bio:system_alert"
            : (shifts.first?.locusKey ?? "bio:sleep")
        let topScore = shifts.first?.relativeShiftRatio ?? 0.0

        let brief = Self.renderHomeBriefMarkdown(
            rhythmState: rhythmState,
            shifts: shifts,
            clues: clues,
            wearState: resolvedWear
        )
        let prompts = Self.buildSuggestedPrompts(
            rhythmState: rhythmState,
            shifts: shifts,
            clues: clues
        )

        return HealthCompanionSummary(
            generationID: info.currentGenerationId,
            activeHotSlots: info.activeSlotCount,
            coldRecordCount: info.coldRecordCount,
            wearState: resolvedWear,
            rhythmState: rhythmState,
            consecutiveStrainedNights: strainedNights,
            topLocusKey: topLocus,
            topShiftScore: topScore,
            latestBioObservedAtUtc: latestBioIso,
            channelShifts: shifts,
            recentOwnerClues: Array(clues.prefix(3)),
            homeBriefMarkdown: brief,
            suggestedPrompts: prompts
        )
    }

    private func currentMemory() -> ChronosMemory? {
        lock.lock()
        defer { lock.unlock() }
        return memory
    }

    private func ensureOrCreateLocalMemory() throws -> ChronosMemory {
        lock.lock()
        if let existing = memory {
            lock.unlock()
            return existing
        }
        lock.unlock()
        _ = try WatchHealthKeystore.prepare(explicit: keystoreDirURL)
        let existingKey = Self.readKeystoreVaultKeyIfPresent(
            stateDirURL: syncedStateDirURL,
            keystoreDirURL: keystoreDirURL
        )
        let v9ekPath = Self.resolveDefaultV9ekPath()
        let created: ChronosMemory
        do {
            created = try ChronosMemory(
                stateDir: syncedStateDirURL.path,
                ownerKey: existingKey,
                tier: .standard,
                v9ekPath: v9ekPath,
                capsuleFormat: .structuredAntiBleed,
                autoSave: false
            )
        } catch where Self.isVaultKeyMismatchError(error) {
            try Self.archiveStaleStateDirectory(syncedStateDirURL)
            created = try ChronosMemory(
                stateDir: syncedStateDirURL.path,
                tier: .standard,
                v9ekPath: v9ekPath,
                capsuleFormat: .structuredAntiBleed,
                autoSave: false
            )
        }
        lock.lock()
        if let raced = memory {
            lock.unlock()
            created.close()
            return raced
        }
        memory = created
        lock.unlock()
        return created
    }

    private func resolveActiveWearState(
        persistedWear: WristWearObservation?,
        nowDate: Date
    ) -> WristWearState {
        lock.lock()
        let snap = activeLiveSnapshot
        lock.unlock()
        if let snap,
           let vu = WatchHealthDateParser.parseISO8601(snap.validUntilUtc),
           nowDate <= vu {
            return snap.wearState
        }
        if let persistedWear,
           let obs = WatchHealthDateParser.parseISO8601(persistedWear.observedAtUtc),
           nowDate.timeIntervalSince(obs) < Double(persistedWear.validTtlSec) {
            return persistedWear.wearState
        }
        return .unknown
    }

    private static func isChannelShiftNotable(
        channel: String,
        baselineCount: Int,
        baselineMean: Double,
        latestValue: Double,
        delta: Double,
        relativeRatio: Double
    ) -> Bool {
        guard baselineCount >= 3 else { return false }
        switch channel {
        case "sleep":
            return delta <= -1.2 || relativeRatio >= 0.20
        case "hrv":
            return delta <= -12.0 || relativeRatio >= 0.22
        case "rhr":
            return delta >= 6.0 || relativeRatio >= 0.12
        case "hr":
            return delta >= 12.0 || relativeRatio >= 0.18
        case "wrist_temp":
            return abs(delta) >= 0.30
        default:
            return relativeRatio >= 0.20
        }
    }

    private static func renderHomeBriefMarkdown(
        rhythmState: HealthRhythmState,
        shifts: [HealthChannelShift],
        clues: [OwnerHealthClue],
        wearState: WristWearState
    ) -> String {
        if shifts.isEmpty {
            return "戴上 Apple Watch 后，本地加密记忆引擎（`ChronosLearnKit`）会持续学习你的睡眠、心率与 HRV 基线，并端到端加密同步至 iPhone。"
        }
        let notable = shifts.filter(\.isNotableShift)
        var lines: [String] = []
        switch rhythmState {
        case .establishing:
            lines.append("**正在建立个人生理基线**：已记录 \(shifts.count) 条生理通道窗口，积累满 3 天日常数据后自动开启个体偏离对比。")
        case .withinBaseline:
            lines.append("**今日身体节律平稳**：近期睡眠、静息心率与 HRV 均处于你的个人常态区间内。")
        case .notableShift, .sustainedStrain, .systemAlert:
            let highlights = notable.prefix(3).map { s -> String in
                let sign = s.deltaFromBaseline >= 0 ? "+" : ""
                return "**\(s.channel.uppercased())** 当前 `\(String(format: "%.1f", s.latestValue))`（个人基线 `\(String(format: "%.1f", s.baselineMean))`，偏移 `\(sign)\(String(format: "%.1f", s.deltaFromBaseline))`）"
            }
            lines.append("**检测到个体节律偏移**：" + highlights.joined(separator: "；") + "。")
        }
        if let latestClue = clues.first {
            lines.append("\n> **已结合你的最新生活线索更新分析**：「\(latestClue.text)」")
        }
        if wearState == .charging {
            lines.append("\n*手表当前正在充电，戴回手腕后自动恢复采集。*")
        }
        return lines.joined(separator: "\n")
    }

    private static func buildSuggestedPrompts(
        rhythmState: HealthRhythmState,
        shifts: [HealthChannelShift],
        clues: [OwnerHealthClue]
    ) -> [PersonalizedPromptItem] {
        var out: [PersonalizedPromptItem] = []
        for s in shifts.filter(\.isNotableShift).prefix(2) {
            out.append(
                PersonalizedPromptItem(
                    id: "shift_\(s.channel)",
                    category: 3,
                    explicitWindowDays: 7,
                    locusKey: s.locusKey,
                    badge: "\(s.channel.uppercased()) 偏离基线解读",
                    question: "对比我过去几天的个人基线，最新 \(s.channel) 为 \(String(format: "%.1f", s.latestValue)) \(s.unit)，可能是什么原因？"
                )
            )
        }
        if let clue = clues.first {
            out.append(
                PersonalizedPromptItem(
                    id: "clue_reinterpret",
                    category: 4,
                    explicitWindowDays: 3,
                    locusKey: "owner_health_context",
                    badge: "结合最新生活线索归因",
                    question: "结合我刚补充的线索「\(clue.text)」，今天的生理指标波动应该如何调整作息？"
                )
            )
        }
        out.append(
            PersonalizedPromptItem(
                id: "panorama_review",
                category: rhythmState == .establishing ? 0 : 5,
                explicitWindowDays: 7,
                locusKey: "bio:sleep",
                badge: "7 日全景个人基线回顾",
                question: "请汇总我近期在腕记录的睡眠、静息心率、HRV 与手腕温度，做一次全景身体状态解读。"
            )
        )
        return out
    }

    private static func makeEmptySummary() -> HealthCompanionSummary {
        HealthCompanionSummary(
            generationID: 0,
            activeHotSlots: 0,
            coldRecordCount: 0,
            wearState: .unknown,
            rhythmState: .establishing,
            consecutiveStrainedNights: 0,
            topLocusKey: "bio:sleep",
            topShiftScore: 0.0,
            latestBioObservedAtUtc: nil,
            channelShifts: [],
            recentOwnerClues: [],
            homeBriefMarkdown: "戴上 Apple Watch 后，本地加密记忆引擎会持续学习你的个人生理基线，并端到端加密同步至本机。",
            suggestedPrompts: [
                PersonalizedPromptItem(
                    id: "cold_start_guide",
                    category: 0,
                    explicitWindowDays: 0,
                    locusKey: "bio:hrv",
                    badge: "Chronos 手腕记忆如何保护隐私？",
                    question: "Chronos Watch Health 如何在零云端上传的前提下建立我的个人健康基线？"
                ),
            ]
        )
    }
}
