// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

#if os(iOS) && canImport(ActivityKit)
import ActivityKit
import Foundation

public struct PulseCompanionActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var wearStateRaw: Int32
        public var attentionLevel: Int
        public var focusTitle: String
        public var focusSymbol: String
        public var statusHeadline: String
        public var statusDetail: String
        public var lastObservedEpoch: Double
        public var activeChannelCount: Int
        public var motionTag: String
        public var todaySteps: Int?
        public var todayActiveKcal: Int?
        public var sourceGenerationID: Int
        public var isActivityFromToday: Bool

        public init(
            wearStateRaw: Int32,
            attentionLevel: Int,
            focusTitle: String,
            focusSymbol: String,
            statusHeadline: String,
            statusDetail: String,
            lastObservedEpoch: Double,
            activeChannelCount: Int,
            motionTag: String = "",
            todaySteps: Int? = nil,
            todayActiveKcal: Int? = nil,
            sourceGenerationID: Int = 0,
            isActivityFromToday: Bool = false
        ) {
            self.wearStateRaw = wearStateRaw
            self.attentionLevel = attentionLevel
            self.focusTitle = focusTitle
            self.focusSymbol = focusSymbol
            self.statusHeadline = statusHeadline
            self.statusDetail = statusDetail
            self.lastObservedEpoch = lastObservedEpoch
            self.activeChannelCount = activeChannelCount
            self.motionTag = motionTag
            self.todaySteps = todaySteps
            self.todayActiveKcal = todayActiveKcal
            self.sourceGenerationID = sourceGenerationID
            self.isActivityFromToday = isActivityFromToday
        }
    }

    public var companionName: String

    public init(companionName: String = "Chronos Pulse") {
        self.companionName = companionName
    }
}
#endif
