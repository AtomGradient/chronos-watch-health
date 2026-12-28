// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import ActivityKit
import SwiftUI
#if canImport(WatchHealthCore)
import WatchHealthCore
#endif
import WidgetKit

private enum LiveCardPalette {
    static let cardTop = Color(red: 0.075, green: 0.145, blue: 0.168)
    static let cardBottom = Color(red: 0.055, green: 0.105, blue: 0.125)
    static let surfacePill = Color.white.opacity(0.09)
    static let hairline = Color.white.opacity(0.12)
    static let inkPrimary = Color(red: 0.945, green: 0.968, blue: 0.962)
    static let inkSecondary = Color(red: 0.710, green: 0.780, blue: 0.792)
    static let calmTurquoise = Color(red: 0.255, green: 0.765, blue: 0.695)
    static let careAmber = Color(red: 0.895, green: 0.665, blue: 0.365)
    static let neutralMist = Color(red: 0.585, green: 0.655, blue: 0.675)

    static func accent(wearRaw: Int32, attentionLevel: Int, isStale: Bool) -> Color {
        if isStale || wearRaw == 2 || wearRaw == 3 {
            return neutralMist
        }
        if attentionLevel >= 1 {
            return careAmber
        }
        return calmTurquoise
    }
}

private struct LiveCardStatus {
    let title: LocalizedStringKey
    let compactTitle: LocalizedStringKey
    let symbol: String

    static func resolve(
        state: PulseCompanionActivityAttributes.ContentState,
        isStale: Bool
    ) -> Self {
        if isStale {
            return Self(title: "上次记录", compactTitle: "上次", symbol: "clock")
        }
        switch (state.wearStateRaw, state.motionTag) {
        case (2, _):
            return Self(title: "手表未佩戴", compactTitle: "离腕", symbol: "applewatch")
        case (3, _):
            return Self(title: "手表充电中", compactTitle: "充电", symbol: "bolt.fill")
        case (1, "walking"):
            return Self(title: "步行中", compactTitle: "步行", symbol: "figure.walk")
        case (1, "running"):
            return Self(title: "跑步中", compactTitle: "跑步", symbol: "figure.run")
        case (1, "sedentary"):
            return Self(title: "活动较少", compactTitle: "少动", symbol: "applewatch.watchface")
        case (1, "resting"):
            return Self(title: "静息守护中", compactTitle: "静息", symbol: "applewatch.watchface")
        case (1, "sleep"):
            return Self(title: "睡眠时段", compactTitle: "睡眠", symbol: "moon.stars")
        case (1, _):
            return Self(title: "在腕守护中", compactTitle: "在腕", symbol: "applewatch.watchface")
        default:
            return Self(title: "佩戴待确认", compactTitle: "待确认", symbol: "applewatch")
        }
    }
}

struct PulseLockScreenLiveCardView: View {
    let state: PulseCompanionActivityAttributes.ContentState
    let isStale: Bool

    private var accentColor: Color {
        LiveCardPalette.accent(
            wearRaw: state.wearStateRaw,
            attentionLevel: state.attentionLevel,
            isStale: isStale
        )
    }

    private var activityTotals: String? {
        let values = [
            state.todaySteps.map { "\($0.formatted()) 步" },
            state.todayActiveKcal.map { "\($0.formatted()) kcal" },
        ].compactMap { $0 }
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }

    private var lastObservedDate: Date? {
        guard state.lastObservedEpoch > 0, state.lastObservedEpoch.isFinite else { return nil }
        return Date(timeIntervalSince1970: state.lastObservedEpoch)
    }

    private var activityPeriod: String {
        !isStale && state.isActivityFromToday ? "今日" : "当日"
    }

    var body: some View {
        let status = LiveCardStatus.resolve(state: state, isStale: isStale)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Chronos Pulse")
                    .font(.caption.weight(.semibold))
                    .fontDesign(.rounded)
                    .foregroundStyle(LiveCardPalette.inkSecondary)
                Spacer(minLength: 8)
                HStack(spacing: 5) {
                    Image(systemName: status.symbol)
                        .foregroundStyle(accentColor)
                        .accessibilityHidden(true)
                    Text(status.title)
                        .foregroundStyle(LiveCardPalette.inkPrimary)
                }
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(LiveCardPalette.surfacePill, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(accentColor.opacity(0.32), lineWidth: 0.8)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: state.focusSymbol)
                    .foregroundStyle(accentColor)
                    .accessibilityHidden(true)
                Text(state.statusHeadline)
                    .fontDesign(.rounded)
                    .foregroundStyle(LiveCardPalette.inkPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.headline.weight(.semibold))

            if let activityTotals {
                Text("\(activityPeriod) \(activityTotals)")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(LiveCardPalette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LiveCardPalette.surfacePill, in: RoundedRectangle(cornerRadius: 9))
            } else if !isStale, !state.statusDetail.isEmpty {
                Text(state.statusDetail)
                    .font(.caption)
                    .foregroundStyle(LiveCardPalette.inkSecondary)
                    .lineLimit(2)
            }

            Rectangle()
                .fill(LiveCardPalette.hairline)
                .frame(height: 1)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                observationLabel
                    .font(.caption2)
                    .foregroundStyle(LiveCardPalette.inkSecondary)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Text("深度解读")
                        .font(.caption.weight(.semibold))
                    Image(systemName: "arrow.up.right")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(accentColor)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            LinearGradient(
                colors: [LiveCardPalette.cardTop, LiveCardPalette.cardBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .widgetURL(URL(string: "chronospulse://insight"))
    }

    @ViewBuilder
    private var observationLabel: some View {
        if let lastObservedDate {
            Text("观测于 \(lastObservedDate, style: .relative)前")
        } else if state.sourceGenerationID > 0 {
            Text("手表同步版本 #\(state.sourceGenerationID)")
        } else if state.activeChannelCount > 0 {
            Text("\(state.activeChannelCount) 项活跃节律")
        }
    }
}

struct PulseLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PulseCompanionActivityAttributes.self) { context in
            PulseLockScreenLiveCardView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(LiveCardPalette.cardBottom.opacity(0.94))
                .activitySystemActionForegroundColor(LiveCardPalette.inkPrimary)
        } dynamicIsland: { context in
            let status = LiveCardStatus.resolve(state: context.state, isStale: context.isStale)
            let accent = LiveCardPalette.accent(
                wearRaw: context.state.wearStateRaw,
                attentionLevel: context.state.attentionLevel,
                isStale: context.isStale
            )
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.focusSymbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(accent)
                            .accessibilityHidden(true)
                        Text(context.state.focusTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(LiveCardPalette.inkPrimary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(status.title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(accent)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.state.statusHeadline)
                            .font(.subheadline.weight(.semibold))
                            .fontDesign(.rounded)
                            .foregroundStyle(LiveCardPalette.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        if !context.isStale {
                            Text(context.state.statusDetail)
                                .font(.caption)
                                .foregroundStyle(LiveCardPalette.inkSecondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: status.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
            } compactTrailing: {
                Text(status.compactTitle)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
            } minimal: {
                Image(systemName: status.symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .accessibilityLabel(Text(status.title))
            }
            .widgetURL(URL(string: "chronospulse://insight"))
            .keylineTint(accent)
        }
    }
}

@main
struct ChronosPulseIOSWidgetBundle: WidgetBundle {
    var body: some Widget {
        PulseLiveActivityWidget()
    }
}
