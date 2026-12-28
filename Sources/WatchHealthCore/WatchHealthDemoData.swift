// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import Foundation

/// Built-in 5-day synthetic physiological stream (`sleep`, `rhr`, `hrv`, `wrist_temp`, `hr`, `env_daylight`)
/// followed by an acute sleep-deprivation + autonomic strain shift and an owner lifestyle clue.
/// Enables instant hands-on testing in Xcode Simulators or `swift test` without requiring a physical Apple Watch.
public enum WatchHealthDemoData {
    public static func makeDefaultFiveDayTrace() -> SyntheticHealthTrace {
        SyntheticHealthTrace(
            schema: "chronos_v9_health_synthetic_trace_v1",
            lineageID: WatchHealthConstants.lineageID,
            description: "Synthetic 5-day personal physiological baseline stream followed by an acute sleep-deprivation + autonomic strain shift and subsequent owner causal clue (zero real user PII).",
            baselineObservations: [
                HealthWindowObservation(channel: "sleep", observedAtUtc: "2026-11-18T07:00:00Z", value: 7.6, minVal: 7.6, maxVal: 7.6, sampleCount: 1, unit: "hours_total_deep_1.6h", motion: "sleep"),
                HealthWindowObservation(channel: "rhr", observedAtUtc: "2026-11-18T07:15:00Z", value: 57.0, minVal: 55.0, maxVal: 59.0, sampleCount: 6, unit: "bpm", motion: "resting"),
                HealthWindowObservation(channel: "hrv", observedAtUtc: "2026-11-18T07:20:00Z", value: 64.0, minVal: 60.0, maxVal: 68.0, sampleCount: 4, unit: "ms_sdnn", motion: "resting"),
                HealthWindowObservation(channel: "wrist_temp", observedAtUtc: "2026-11-18T07:25:00Z", value: 0.05, minVal: -0.05, maxVal: 0.12, sampleCount: 1, unit: "degC_delta", motion: "sleep"),
                HealthWindowObservation(channel: "hr", observedAtUtc: "2026-11-18T14:30:00Z", value: 66.0, minVal: 62.0, maxVal: 71.0, sampleCount: 12, unit: "bpm", motion: "sedentary"),

                HealthWindowObservation(channel: "sleep", observedAtUtc: "2026-11-19T07:05:00Z", value: 7.5, minVal: 7.5, maxVal: 7.5, sampleCount: 1, unit: "hours_total_deep_1.5h", motion: "sleep"),
                HealthWindowObservation(channel: "rhr", observedAtUtc: "2026-11-19T07:15:00Z", value: 58.0, minVal: 56.0, maxVal: 60.0, sampleCount: 6, unit: "bpm", motion: "resting"),
                HealthWindowObservation(channel: "hrv", observedAtUtc: "2026-11-19T07:20:00Z", value: 62.5, minVal: 59.0, maxVal: 66.0, sampleCount: 4, unit: "ms_sdnn", motion: "resting"),
                HealthWindowObservation(channel: "hr", observedAtUtc: "2026-11-19T14:30:00Z", value: 67.0, minVal: 63.0, maxVal: 72.0, sampleCount: 11, unit: "bpm", motion: "sedentary"),

                HealthWindowObservation(channel: "sleep", observedAtUtc: "2026-11-20T07:00:00Z", value: 7.7, minVal: 7.7, maxVal: 7.7, sampleCount: 1, unit: "hours_total_deep_1.6h", motion: "sleep"),
                HealthWindowObservation(channel: "rhr", observedAtUtc: "2026-11-20T07:15:00Z", value: 57.5, minVal: 55.0, maxVal: 59.0, sampleCount: 6, unit: "bpm", motion: "resting"),
                HealthWindowObservation(channel: "hrv", observedAtUtc: "2026-11-20T07:20:00Z", value: 65.0, minVal: 61.0, maxVal: 69.0, sampleCount: 4, unit: "ms_sdnn", motion: "resting"),
                HealthWindowObservation(channel: "hr", observedAtUtc: "2026-11-20T14:30:00Z", value: 65.5, minVal: 61.0, maxVal: 70.0, sampleCount: 12, unit: "bpm", motion: "sedentary"),

                HealthWindowObservation(channel: "sleep", observedAtUtc: "2026-11-21T07:10:00Z", value: 7.6, minVal: 7.6, maxVal: 7.6, sampleCount: 1, unit: "hours_total_deep_1.5h", motion: "sleep"),
                HealthWindowObservation(channel: "rhr", observedAtUtc: "2026-11-21T07:20:00Z", value: 58.0, minVal: 56.0, maxVal: 60.0, sampleCount: 6, unit: "bpm", motion: "resting"),
                HealthWindowObservation(channel: "hrv", observedAtUtc: "2026-11-21T07:25:00Z", value: 63.5, minVal: 60.0, maxVal: 67.0, sampleCount: 4, unit: "ms_sdnn", motion: "resting"),
                HealthWindowObservation(channel: "hr", observedAtUtc: "2026-11-21T14:30:00Z", value: 66.5, minVal: 62.0, maxVal: 71.0, sampleCount: 10, unit: "bpm", motion: "sedentary"),
            ],
            deviationObservations: [
                HealthWindowObservation(channel: "sleep", observedAtUtc: "2026-11-22T07:30:00Z", value: 4.8, minVal: 4.8, maxVal: 4.8, sampleCount: 1, unit: "hours_total_deep_0.6h", motion: "sleep"),
                HealthWindowObservation(channel: "rhr", observedAtUtc: "2026-11-22T07:45:00Z", value: 69.0, minVal: 67.0, maxVal: 72.0, sampleCount: 6, unit: "bpm", motion: "resting"),
                HealthWindowObservation(channel: "hrv", observedAtUtc: "2026-11-22T07:50:00Z", value: 34.0, minVal: 31.0, maxVal: 38.0, sampleCount: 5, unit: "ms_sdnn", motion: "resting"),
                HealthWindowObservation(channel: "wrist_temp", observedAtUtc: "2026-11-22T07:55:00Z", value: 0.48, minVal: 0.42, maxVal: 0.54, sampleCount: 1, unit: "degC_delta", motion: "sleep"),
                HealthWindowObservation(channel: "hr", observedAtUtc: "2026-11-22T14:30:00Z", value: 86.0, minVal: 81.0, maxVal: 92.0, sampleCount: 14, unit: "bpm", motion: "sedentary"),
            ],
            ownerClue: OwnerHealthClue(
                timestampUtc: "2026-11-22T15:00:00Z",
                topic: "owner_health_context",
                text: "昨晚改方案到凌晨两点半才睡，今天中午连喝了两杯双份冰美式咖啡，没有发烧感冒症状。"
            ),
            evaluationQueries: [
                "deviation_query": "对比我过去几天的个人基线，2026-11-22 我的 HRV、静息心率和睡眠时长有哪些变化？",
                "ood_zero_gate_query": "东京成田机场到新宿特快列车时刻表是什么？",
            ]
        )
    }

    /// Returns the 5-day physiological trace anchored to `endingAt` so 24h TTL windows
    /// remain live and queryable at wall-clock `NOW` during interactive simulator or device demos.
    public static func makeFiveDayTrace(endingAt anchorDate: Date = Date()) -> SyntheticHealthTrace {
        let base = makeDefaultFiveDayTrace()
        guard let refEnd = WatchHealthDateParser.parseISO8601("2026-11-22T15:00:00Z") else {
            return base
        }
        let delta = anchorDate.timeIntervalSince(refEnd)
        func shift(_ iso: String) -> String {
            guard let d = WatchHealthDateParser.parseISO8601(iso) else { return iso }
            return WatchHealthDateParser.formatUTC(d.addingTimeInterval(delta))
        }
        func shiftObs(_ obs: HealthWindowObservation) -> HealthWindowObservation {
            var copy = obs
            copy.observedAtUtc = shift(obs.observedAtUtc)
            if let ws = obs.windowStartUtc {
                copy.windowStartUtc = shift(ws)
            }
            return copy
        }
        var clue = base.ownerClue
        clue.timestampUtc = shift(clue.timestampUtc)
        return SyntheticHealthTrace(
            schema: base.schema,
            lineageID: base.lineageID,
            description: base.description,
            baselineObservations: base.baselineObservations.map(shiftObs),
            deviationObservations: base.deviationObservations.map(shiftObs),
            ownerClue: clue,
            evaluationQueries: base.evaluationQueries
        )
    }
}
