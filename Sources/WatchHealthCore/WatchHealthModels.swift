// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import Darwin
import Foundation

public enum WatchHealthConstants {
    public static let sdkVersion = "0.8.0"
    public static let lineageID = "chronos-v9-personal-health-v1"
    public static let federatedHandlesEnvelopeSchema = "chronos.pulse.federated_handles.v1"
    public static let watchAppGroupID = "group.com.atomgradient.chronospulse"
    public static let bgTaskIdentifier = "com.atomgradient.chronospulse.silentcpu"
    public static let notificationCategoryID = "CHRONOS_PULSE_HEALTH_INSIGHT"
    public static let sharedGenDefaultsKey = "chronos_pulse_watch_gen"
    public static let sharedStepsDefaultsKey = "chronos_pulse_watch_steps"
    public static let sharedLastSyncEpochKey = "chronos_pulse_watch_last_sync_epoch"
    public static let sharedWearStateKey = "chronos_pulse_watch_wear_state"
    public static let sharedWearObservedEpochKey = "chronos_pulse_watch_wear_obs_epoch"
    public static let sharedLastBioEpochKey = "chronos_pulse_watch_last_bio_epoch"
    public static let sharedLastClosedWindowEpochKey = "chronos_pulse_watch_closed_win_epoch"
    public static let sharedPhoneAckedGenKey = "chronos_pulse_watch_phone_acked_gen"
    public static let defaultWearTTLSeconds: TimeInterval = 5400.0
    public static let liveSnapshotContextKey = "chronos_pulse_live_snapshot_json"
    public static let phoneAckGenContextKey = "chronos_pulse_phone_ack_gen"
    public static let watchPubkeyContextKey = "chronos_pulse_watch_pubkey"
    public static let phonePubkeyContextKey = "chronos_pulse_phone_pubkey"
    public static let ownerClueMessageKey = "chronos_pulse_owner_clue_json"
    public static let reminderOutcomeMessageKey = "chronos_pulse_reminder_outcome_json"
}

public enum WristWearState: Int32, Codable, Sendable, Equatable {
    case unknown = 0
    case onWrist = 1
    case offWrist = 2
    case charging = 3
}

public enum HealthRhythmState: Int32, Codable, Sendable, Equatable {
    case establishing = 0
    case withinBaseline = 1
    case notableShift = 2
    case systemAlert = 3
    case sustainedStrain = 4
}

public enum WatchGuardianState: String, Codable, Sendable, Equatable {
    case unauthorized
    case idle
    case syncing
    case delivered
    case failed
}

public enum PhoneGuardianState: String, Codable, Sendable, Equatable {
    case waitingFirstSync
    case synced
    case rejected
}

public struct HealthWindowObservation: Codable, Sendable, Equatable {
    public var channel: String
    public var observedAtUtc: String
    public var windowStartUtc: String?
    public var value: Double
    public var minVal: Double
    public var maxVal: Double
    public var sampleCount: Int32
    public var validTtlSec: Int32
    public var unit: String
    public var motion: String
    public var isSystemAlert: Int32

    enum CodingKeys: String, CodingKey {
        case channel
        case observedAtUtc = "observed_at_utc"
        case windowStartUtc = "window_start_utc"
        case value
        case minVal = "min_val"
        case maxVal = "max_val"
        case sampleCount = "sample_count"
        case validTtlSec = "valid_ttl_sec"
        case unit
        case motion
        case isSystemAlert = "is_system_alert"
    }

    public init(
        channel: String,
        observedAtUtc: String,
        windowStartUtc: String? = nil,
        value: Double,
        minVal: Double? = nil,
        maxVal: Double? = nil,
        sampleCount: Int32 = 1,
        validTtlSec: Int32 = 86400,
        unit: String,
        motion: String,
        isSystemAlert: Int32 = 0
    ) {
        self.channel = channel
        self.observedAtUtc = observedAtUtc
        self.windowStartUtc = windowStartUtc
        self.value = value
        self.minVal = minVal ?? value
        self.maxVal = maxVal ?? value
        self.sampleCount = max(1, sampleCount)
        self.validTtlSec = validTtlSec
        self.unit = unit
        self.motion = motion
        self.isSystemAlert = isSystemAlert
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let ch = try c.decode(String.self, forKey: .channel)
        let obs = try c.decode(String.self, forKey: .observedAtUtc)
        let ws = try c.decodeIfPresent(String.self, forKey: .windowStartUtc)
        let val = try c.decode(Double.self, forKey: .value)
        let mn = try c.decodeIfPresent(Double.self, forKey: .minVal) ?? val
        let mx = try c.decodeIfPresent(Double.self, forKey: .maxVal) ?? val
        let sc = try c.decodeIfPresent(Int32.self, forKey: .sampleCount) ?? 1
        let ttl = try c.decodeIfPresent(Int32.self, forKey: .validTtlSec) ?? 86400
        let un = try c.decode(String.self, forKey: .unit)
        let mo = try c.decodeIfPresent(String.self, forKey: .motion) ?? "resting"
        let alert = try c.decodeIfPresent(Int32.self, forKey: .isSystemAlert) ?? 0
        self.init(
            channel: ch,
            observedAtUtc: obs,
            windowStartUtc: ws,
            value: val,
            minVal: mn,
            maxVal: mx,
            sampleCount: sc,
            validTtlSec: ttl,
            unit: un,
            motion: mo,
            isSystemAlert: alert
        )
    }

    public var canonicalTopic: String {
        isSystemAlert != 0 ? "bio:system_alert" : "bio:\(channel)"
    }

    public func validate() -> Bool {
        let allowedChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_")
        guard !channel.isEmpty,
              channel.count <= 31,
              let first = channel.unicodeScalars.first,
              CharacterSet.lowercaseLetters.contains(first),
              channel.unicodeScalars.allSatisfy({ allowedChars.contains($0) }) else {
            return false
        }
        guard value.isFinite, minVal.isFinite, maxVal.isFinite, maxVal >= minVal else {
            return false
        }
        guard sampleCount >= 1, !unit.isEmpty, !observedAtUtc.isEmpty else {
            return false
        }
        guard WatchHealthDateParser.parseISO8601(observedAtUtc) != nil else {
            return false
        }
        return true
    }

    public func toStructuredMemoryPayload() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }
}

public struct WristWearObservation: Codable, Sendable, Equatable {
    public var wearState: WristWearState
    public var observedAtUtc: String
    public var validTtlSec: Int32

    public init(
        wearState: WristWearState,
        observedAtUtc: String,
        validTtlSec: Int32 = 5400
    ) {
        self.wearState = wearState
        self.observedAtUtc = observedAtUtc
        self.validTtlSec = validTtlSec > 0 ? validTtlSec : 5400
    }

    public func toStructuredMemoryPayload() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }
}

public struct OwnerHealthClue: Codable, Sendable, Equatable {
    public var timestampUtc: String
    public var topic: String
    public var text: String

    enum CodingKeys: String, CodingKey {
        case timestampUtc = "timestamp_utc"
        case topic
        case text
    }

    public init(
        timestampUtc: String,
        topic: String = "owner_health_context",
        text: String
    ) {
        self.timestampUtc = timestampUtc
        self.topic = topic
        self.text = text
    }
}

/// Outcome polarity for health reminder adoption vs. dismissal (`V9SP` strategy prototype consolidation).
public enum HealthReminderFeedbackPolarity: Int32, Codable, Sendable, Equatable {
    /// Owner adopted or confirmed the health reminder (`ChronosLearnOutcomeStatus.succeeded = 1`).
    case adopted = 1
    /// Owner dismissed or snoozed an unhelpful/ill-timed reminder (`ChronosLearnOutcomeStatus.failed = 2`).
    case dismissed = 2
}

/// Action-outcome feedback record enabling `V9SP` strategy prototype & `.v9pp` polarity adaptation across Watch, iPhone, and Mac (`Chronos Jarvis`).
public struct HealthReminderOutcomeFeedback: Codable, Sendable, Equatable {
    public var reminderID: String
    public var topic: String
    public var actionSummary: String
    public var polarity: HealthReminderFeedbackPolarity
    public var observedAtUtc: String
    public var receiptSource: String

    enum CodingKeys: String, CodingKey {
        case reminderID = "reminder_id"
        case topic
        case actionSummary = "action_summary"
        case polarity
        case observedAtUtc = "observed_at_utc"
        case receiptSource = "receipt_source"
    }

    public init(
        reminderID: String,
        topic: String = "health_reminder_policy",
        actionSummary: String,
        polarity: HealthReminderFeedbackPolarity,
        observedAtUtc: String,
        receiptSource: String = "chronos_pulse_companion"
    ) {
        self.reminderID = reminderID
        self.topic = topic
        self.actionSummary = actionSummary
        self.polarity = polarity
        self.observedAtUtc = observedAtUtc
        self.receiptSource = receiptSource
    }
}

/// Per-slot `256d` (`Z_256`) manifold cognitive handle snapshot exported for cross-node federated inspection & relay.
public struct FederatedCognitiveHandleSlot: Codable, Sendable, Equatable {
    public let originEventID: String
    public let topic: String
    public let source: String
    public let observedAtUtc: String
    public let validEndUtc: String
    public let observationKind: Int
    public let outcomeStatus: Int32
    public let activeSpanCount: Int32
    public let activeSubspanMask: UInt16
    public let spanDimension: Int32
    public let spansZ256: [Float]

    public init(
        originEventID: String,
        topic: String,
        source: String,
        observedAtUtc: String,
        validEndUtc: String,
        observationKind: Int,
        outcomeStatus: Int32,
        activeSpanCount: Int32,
        activeSubspanMask: UInt16,
        spanDimension: Int32 = 256,
        spansZ256: [Float]
    ) {
        self.originEventID = originEventID
        self.topic = topic
        self.source = source
        self.observedAtUtc = observedAtUtc
        self.validEndUtc = validEndUtc
        self.observationKind = observationKind
        self.outcomeStatus = outcomeStatus
        self.activeSpanCount = activeSpanCount
        self.activeSubspanMask = activeSubspanMask
        self.spanDimension = spanDimension
        self.spansZ256 = spansZ256
    }
}

/// Zero-raw-key `256d` cognitive handle envelope describing a node's active `H/C` manifold handles and digests.
public struct FederatedCognitiveHandleEnvelope: Codable, Sendable, Equatable {
    public let schema: String
    public let sdkVersion: String
    public let lineageID: String
    public let generationID: Int32
    public let hotCognitiveDigest: String
    public let coldRecordsDigest: String
    public let exportedAtUtc: String
    public let slots: [FederatedCognitiveHandleSlot]

    public init(
        schema: String = WatchHealthConstants.federatedHandlesEnvelopeSchema,
        sdkVersion: String = WatchHealthConstants.sdkVersion,
        lineageID: String = WatchHealthConstants.lineageID,
        generationID: Int32,
        hotCognitiveDigest: String,
        coldRecordsDigest: String,
        exportedAtUtc: String,
        slots: [FederatedCognitiveHandleSlot]
    ) {
        self.schema = schema
        self.sdkVersion = sdkVersion
        self.lineageID = lineageID
        self.generationID = generationID
        self.hotCognitiveDigest = hotCognitiveDigest
        self.coldRecordsDigest = coldRecordsDigest
        self.exportedAtUtc = exportedAtUtc
        self.slots = slots
    }
}

/// Receipt returned by `PhoneHealthCompanionNode.mergeWatchBundle(from:passphrase:)` after commutatively merging
/// or bootstrapping an incoming encrypted Watch `.chronosbundle`.
public struct WatchBundleMergeOutcome: Sendable, Equatable {
    public let mergedGenerationId: Int32
    public let activeSlotCount: Int32
    public let coldRecordCount: Int32
    public let dedupedEventCount: Int32
    public let tombstoneSuppressedCount: Int32
    public let hotCognitiveDigest: String
    public let coldRecordsDigest: String
    public let didPerformBranchMerge: Bool

    public init(
        mergedGenerationId: Int32,
        activeSlotCount: Int32,
        coldRecordCount: Int32,
        dedupedEventCount: Int32,
        tombstoneSuppressedCount: Int32,
        hotCognitiveDigest: String,
        coldRecordsDigest: String,
        didPerformBranchMerge: Bool
    ) {
        self.mergedGenerationId = mergedGenerationId
        self.activeSlotCount = activeSlotCount
        self.coldRecordCount = coldRecordCount
        self.dedupedEventCount = dedupedEventCount
        self.tombstoneSuppressedCount = tombstoneSuppressedCount
        self.hotCognitiveDigest = hotCognitiveDigest
        self.coldRecordsDigest = coldRecordsDigest
        self.didPerformBranchMerge = didPerformBranchMerge
    }
}

public struct WristLiveSnapshot: Codable, Sendable, Equatable {
    public var schemaVersion: Int32
    public var sourceGenerationID: Int32
    public var sequenceID: Int64
    public var wearState: WristWearState
    public var recentHeartRateBpm: Double?
    public var todaySteps: Int?
    public var todayActiveKcal: Double?
    public var motion: String
    public var observedAtUtc: String
    public var validUntilUtc: String

    public init(
        schemaVersion: Int32 = 1,
        sourceGenerationID: Int32,
        sequenceID: Int64,
        wearState: WristWearState,
        recentHeartRateBpm: Double? = nil,
        todaySteps: Int? = nil,
        todayActiveKcal: Double? = nil,
        motion: String = "resting",
        observedAtUtc: String,
        validUntilUtc: String
    ) {
        self.schemaVersion = schemaVersion
        self.sourceGenerationID = sourceGenerationID
        self.sequenceID = sequenceID
        self.wearState = wearState
        self.recentHeartRateBpm = recentHeartRateBpm
        self.todaySteps = todaySteps
        self.todayActiveKcal = todayActiveKcal
        self.motion = motion
        self.observedAtUtc = observedAtUtc
        self.validUntilUtc = validUntilUtc
    }
}

public struct PersonalizedPromptItem: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let category: Int32
    public let explicitWindowDays: Int
    public let locusKey: String
    public let badge: String
    public let question: String

    public init(
        id: String,
        category: Int32,
        explicitWindowDays: Int,
        locusKey: String,
        badge: String,
        question: String
    ) {
        self.id = id
        self.category = category
        self.explicitWindowDays = explicitWindowDays
        self.locusKey = locusKey
        self.badge = badge
        self.question = question
    }
}

public struct HealthChannelShift: Codable, Sendable, Equatable {
    public let channel: String
    public let locusKey: String
    public let unit: String
    public let baselineMean: Double
    public let baselineCount: Int
    public let latestValue: Double
    public let latestObservedAtUtc: String
    public let deltaFromBaseline: Double
    public let relativeShiftRatio: Double
    public let isNotableShift: Bool
}

public struct HealthCompanionSummary: Codable, Sendable, Equatable {
    public let generationID: Int32
    public let activeHotSlots: Int32
    public let coldRecordCount: Int32
    public let wearState: WristWearState
    public let rhythmState: HealthRhythmState
    public let consecutiveStrainedNights: Int
    public let topLocusKey: String
    public let topShiftScore: Double
    public let latestBioObservedAtUtc: String?
    public let channelShifts: [HealthChannelShift]
    public let recentOwnerClues: [OwnerHealthClue]
    public let homeBriefMarkdown: String
    public let suggestedPrompts: [PersonalizedPromptItem]
}

public struct SyntheticHealthTrace: Codable, Sendable, Equatable {
    public let schema: String
    public let lineageID: String
    public let description: String
    public let baselineObservations: [HealthWindowObservation]
    public let deviationObservations: [HealthWindowObservation]
    public let ownerClue: OwnerHealthClue
    public let evaluationQueries: [String: String]

    enum CodingKeys: String, CodingKey {
        case schema
        case lineageID = "lineage_id"
        case description
        case baselineObservations = "baseline_observations"
        case deviationObservations = "deviation_observations"
        case ownerClue = "owner_clue"
        case evaluationQueries = "evaluation_queries"
    }
}

public enum WatchHealthDateParser {
    public static func parseISO8601(_ iso: String) -> Date? {
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = frac.date(from: iso) {
            return d
        }
        let std = ISO8601DateFormatter()
        std.formatOptions = [.withInternetDateTime]
        return std.date(from: iso)
    }

    public static func formatUTC(_ date: Date = Date()) -> String {
        let std = ISO8601DateFormatter()
        std.formatOptions = [.withInternetDateTime]
        std.timeZone = TimeZone(secondsFromGMT: 0)
        return std.string(from: date)
    }
}

/// Prepares a writable, `0700`-protected sandbox keystore directory for iOS, watchOS, and macOS
/// and binds `CHRONOS_KEYSTORE_DIR` so `ChronosLearnKit` never attempts `mkdir("$HOME/.chronos/keys")`
/// inside read-only iOS/watchOS container roots (`rc = -5`).
public enum WatchHealthKeystore {
    @discardableResult
    public static func prepare(explicit: URL? = nil, anchorDir: URL? = nil) throws -> URL {
        let targetURL: URL
        if let explicit {
            targetURL = explicit
        } else if let rawPtr = Darwin.getenv("CHRONOS_KEYSTORE_DIR"),
                  let rawStr = String(validatingUTF8: rawPtr),
                  !rawStr.isEmpty {
            targetURL = URL(fileURLWithPath: rawStr, isDirectory: true)
        } else if let anchorDir {
            targetURL = anchorDir.appendingPathComponent("keystore", isDirectory: true)
        } else if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            targetURL = docs.appendingPathComponent("ChronosPulseKeystore", isDirectory: true)
        } else {
            targetURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ChronosPulseKeystore", isDirectory: true)
        }

        try FileManager.default.createDirectory(
            at: targetURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        _ = Darwin.chmod(targetURL.path, 0o700)
        _ = Darwin.setenv("CHRONOS_KEYSTORE_DIR", targetURL.path, 1)
        return targetURL
    }
}
