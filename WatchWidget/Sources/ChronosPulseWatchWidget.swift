// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import SwiftUI
import WidgetKit

struct PulseWatchEntry: TimelineEntry {
    let date: Date
    let generation: Int
    let wearStateRaw: Int
    let lastBioDate: Date?
    let lastSyncDate: Date?
    let isPlaceholder: Bool
}

struct PulseWatchProvider: TimelineProvider {
    private static let appGroupID = "group.com.atomgradient.chronospulse"
    private static let genKey = "chronos_pulse_watch_gen"
    private static let wearKey = "chronos_pulse_watch_wear_state"
    private static let wearObsEpochKey = "chronos_pulse_watch_wear_obs_epoch"
    private static let lastBioEpochKey = "chronos_pulse_watch_last_bio_epoch"
    private static let lastSyncEpochKey = "chronos_pulse_watch_last_sync_epoch"
    private static let wearTTLSeconds: TimeInterval = 5400.0

    private static func readCurrentEntry() -> PulseWatchEntry {
        let groupDefaults = UserDefaults(suiteName: appGroupID)
        let gen = groupDefaults?.integer(forKey: genKey) ?? 0
        let rawWear = groupDefaults?.integer(forKey: wearKey) ?? 0
        let wearObsEpoch = groupDefaults?.double(forKey: wearObsEpochKey) ?? 0
        let nowEpoch = Date().timeIntervalSince1970
        let wearValid = wearObsEpoch > 0 && nowEpoch >= wearObsEpoch && (nowEpoch - wearObsEpoch) < wearTTLSeconds
        let wearRaw = wearValid ? rawWear : 0

        let bioEpoch = groupDefaults?.double(forKey: lastBioEpochKey) ?? 0
        let bioDate: Date? = bioEpoch > 0 ? Date(timeIntervalSince1970: bioEpoch) : nil
        let epoch = groupDefaults?.double(forKey: lastSyncEpochKey) ?? 0
        let syncDate: Date? = epoch > 0 ? Date(timeIntervalSince1970: epoch) : nil

        return PulseWatchEntry(
            date: Date(),
            generation: gen,
            wearStateRaw: wearRaw,
            lastBioDate: bioDate,
            lastSyncDate: syncDate,
            isPlaceholder: false
        )
    }

    func placeholder(in context: Context) -> PulseWatchEntry {
        PulseWatchEntry(
            date: Date(),
            generation: 1,
            wearStateRaw: 1,
            lastBioDate: Date().addingTimeInterval(-120),
            lastSyncDate: Date().addingTimeInterval(-120),
            isPlaceholder: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (PulseWatchEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Self.readCurrentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PulseWatchEntry>) -> Void) {
        let entry = Self.readCurrentEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct ChronosPulseWatchWidgetEntryView: View {
    var entry: PulseWatchProvider.Entry
    @Environment(\.widgetFamily) var family

    private var offWristShortText: String? {
        if entry.wearStateRaw == 3 { return "充电中" }
        if entry.wearStateRaw == 2 { return "未佩戴" }
        return nil
    }

    private var referenceDate: Date? {
        entry.lastBioDate ?? entry.lastSyncDate
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                if let paused = offWristShortText {
                    Label("Pulse · \(paused)", systemImage: "waveform.path.ecg")
                } else {
                    Label("Pulse · #\(entry.generation)", systemImage: "waveform.path.ecg")
                }
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 2) {
                        Image(systemName: entry.wearStateRaw == 3 ? "bolt.heart" : "waveform.path.ecg")
                            .font(.body.weight(.semibold))
                            .widgetAccentable()
                        if let paused = offWristShortText {
                            Text(paused).font(.caption2).lineLimit(1)
                        } else if let refDate = referenceDate {
                            Text(refDate, style: .relative).font(.caption2).lineLimit(1)
                        } else {
                            Text("守护").font(.caption2).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
        .redacted(reason: entry.isPlaceholder ? .placeholder : [])
    }
}

@main
struct ChronosPulseWatchWidget: Widget {
    let kind: String = "ChronosPulseWatchWidget"

    private static var supportedFamiliesList: [WidgetFamily] {
        #if os(watchOS)
        return [.accessoryCircular, .accessoryCorner, .accessoryInline]
        #else
        return [.accessoryCircular, .accessoryInline]
        #endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PulseWatchProvider()) { entry in
            ChronosPulseWatchWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Chronos Pulse")
        .description("在表盘安静显示手腕持续记忆同步状态与佩戴情况")
        .supportedFamilies(Self.supportedFamiliesList)
    }
}
