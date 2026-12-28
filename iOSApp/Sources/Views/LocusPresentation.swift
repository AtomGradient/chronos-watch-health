// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

import Foundation

struct LocusPresentationItem: Sendable, Equatable {
    let title: String
    let symbolName: String
}

enum LocusPresentation {
    private static let exactMap: [String: LocusPresentationItem] = [
        "bio:sleep": LocusPresentationItem(title: "睡眠恢复", symbolName: "moon.zzz.fill"),
        "bio:hrv": LocusPresentationItem(title: "HRV 节律", symbolName: "waveform.path.ecg"),
        "bio:rhr": LocusPresentationItem(title: "静息心率", symbolName: "heart.fill"),
        "bio:hr": LocusPresentationItem(title: "近期心率", symbolName: "heart.text.square.fill"),
        "bio:wrist_temp": LocusPresentationItem(title: "手腕温度", symbolName: "thermometer.medium"),
        "bio:resp": LocusPresentationItem(title: "呼吸频率", symbolName: "lungs.fill"),
        "bio:spo2": LocusPresentationItem(title: "血氧", symbolName: "drop.fill"),
        "bio:steps": LocusPresentationItem(title: "日常步数", symbolName: "figure.walk"),
        "bio:energy": LocusPresentationItem(title: "活动能量", symbolName: "flame.fill"),
        "bio:env_daylight": LocusPresentationItem(title: "日照", symbolName: "sun.max.fill"),
        "bio:env_audio": LocusPresentationItem(title: "环境音量", symbolName: "ear.badge.waveform"),
        "bio:system_alert": LocusPresentationItem(title: "心率与节律提醒", symbolName: "bolt.heart.fill"),
    ]

    static let fallback = LocusPresentationItem(title: "身体节律", symbolName: "sparkles")

    static func resolve(_ rawKey: String) -> LocusPresentationItem {
        exactMap[rawKey] ?? fallback
    }
}
