// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 AtomGradient. All rights reserved.

import ChronosLearnKit
import Foundation

public struct IntrospectedMemoryRecord: Sendable, Equatable {
    public let status: String
    public let source: String
    public let topic: String
    public let timestamp: String
    public let validEnd: String
    public let text: String
    public let observationKind: Int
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
                let rec = IntrospectedMemoryRecord(
                    status: (item["status"] as? String) ?? "active",
                    source: (item["source"] as? String) ?? "",
                    topic: (item["topic"] as? String) ?? "",
                    timestamp: (item["timestamp"] as? String) ?? "",
                    validEnd: (item["valid_end"] as? String) ?? "",
                    text: (item["text"] as? String) ?? "",
                    observationKind: (item["observation_kind"] as? Int) ?? 0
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
}
