// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import ChronosLearnKit
import Foundation

public struct IntrospectedMemoryRecord: Sendable, Equatable {
    public let originEventID: String
    public let status: String
    public let source: String
    public let sourceKind: Int
    public let topic: String
    public let timestamp: String
    public let validEnd: String
    public let text: String
    public let observationKind: Int
    public let outcomeStatus: Int32

    public init(
        originEventID: String = "",
        status: String,
        source: String,
        sourceKind: Int = 0,
        topic: String,
        timestamp: String,
        validEnd: String,
        text: String,
        observationKind: Int,
        outcomeStatus: Int32 = 0
    ) {
        self.originEventID = originEventID
        self.status = status
        self.source = source
        self.sourceKind = sourceKind
        self.topic = topic
        self.timestamp = timestamp
        self.validEnd = validEnd
        self.text = text
        self.observationKind = observationKind
        self.outcomeStatus = outcomeStatus
    }
}

public enum WatchHealthIntrospectionDecoder {
    /// Paginates `ChronosMemory.introspect(...)` (`limit <= 64` per page) and decodes structured items.
    public static func extractRecords(
        from memory: ChronosMemory,
        includeCold: Bool = true,
        limit maxTotal: Int = 256
    ) -> [IntrospectedMemoryRecord] {
        var collected: [IntrospectedMemoryRecord] = []
        var offset: Int32 = 0
        let pageSize: Int32 = 64

        while collected.count < maxTotal {
            let stepLimit = min(pageSize, Int32(maxTotal - collected.count))
            guard stepLimit > 0 else { break }
            guard let jsonStr = try? memory.session.introspect(
                sourceFilter: nil,
                includeCold: includeCold,
                limit: stepLimit,
                offset: offset,
                maxJsonBytes: 262_144
            ),
            let data = jsonStr.data(using: .utf8),
            let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let page = root["memories_page"] as? [String: Any],
            let items = page["items"] as? [[String: Any]] else {
                break
            }
            if items.isEmpty {
                break
            }
            for item in items {
                var resolvedOutcome = Int32((item["outcome_status"] as? Int) ?? 0)
                if resolvedOutcome == 0,
                   let receipts = item["receipts"] as? [[String: Any]],
                   let lastReceipt = receipts.last,
                   let rcptStatus = lastReceipt["outcome_status"] as? Int {
                    resolvedOutcome = Int32(rcptStatus)
                }
                let rec = IntrospectedMemoryRecord(
                    originEventID: (item["origin_event_id"] as? String) ?? "",
                    status: (item["status"] as? String) ?? "active",
                    source: (item["source"] as? String) ?? "",
                    sourceKind: (item["source_kind"] as? Int) ?? 0,
                    topic: (item["topic"] as? String) ?? "",
                    timestamp: (item["timestamp"] as? String) ?? "",
                    validEnd: (item["valid_end"] as? String) ?? "",
                    text: (item["text"] as? String) ?? "",
                    observationKind: (item["observation_kind"] as? Int) ?? 0,
                    outcomeStatus: resolvedOutcome
                )
                collected.append(rec)
            }
            if items.count < Int(stepLimit) {
                break
            }
            offset += Int32(items.count)
        }
        return collected
    }

    /// Exports `256d` (`Z_256`) cognitive handle vectors and bitemporal/outcome metadata from an active `ChronosMemory`.
    public static func exportFederatedCognitiveHandles(
        from memory: ChronosMemory,
        limit: Int = 64
    ) throws -> FederatedCognitiveHandleEnvelope {
        let info = try memory.session.info()
        let records = extractRecords(from: memory, includeCold: true, limit: max(1, limit))
        var slots: [FederatedCognitiveHandleSlot] = []
        slots.reserveCapacity(records.count)
        var seenOIDs = Set<String>()

        for rec in records where (rec.status == "active" || rec.status == "episodic") && !rec.originEventID.isEmpty {
            guard seenOIDs.insert(rec.originEventID).inserted else { continue }
            let tel = try? memory.session.epistemicTelemetry(originEventId: rec.originEventID)
            let spanCount = tel?.slotSpanCount ?? 0
            let spanMask = tel?.slotActiveSubspanMask ?? 0
            let spans = tel?.slotSpansZ128 ?? []
            slots.append(
                FederatedCognitiveHandleSlot(
                    originEventID: rec.originEventID,
                    topic: rec.topic,
                    source: rec.source,
                    observedAtUtc: rec.timestamp,
                    validEndUtc: rec.validEnd,
                    observationKind: rec.observationKind,
                    outcomeStatus: rec.outcomeStatus,
                    activeSpanCount: spanCount,
                    activeSubspanMask: spanMask,
                    spanDimension: 256,
                    spansZ256: spans
                )
            )
        }

        return FederatedCognitiveHandleEnvelope(
            generationID: info.currentGenerationId,
            hotCognitiveDigest: info.hotCognitiveDigest,
            coldRecordsDigest: info.coldRecordsDigest,
            exportedAtUtc: WatchHealthDateParser.formatUTC(),
            slots: slots
        )
    }
}
