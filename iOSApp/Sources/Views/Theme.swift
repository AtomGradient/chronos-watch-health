// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

#if os(iOS)
import SwiftUI
import UIKit

enum PulseTheme {
    private static func dynamicColor(
        lightHex: UInt32,
        lightAlpha: CGFloat = 1.0,
        darkHex: UInt32,
        darkAlpha: CGFloat = 1.0
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? darkHex : lightHex
            let alpha = isDark ? darkAlpha : lightAlpha
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: alpha)
        })
    }

    /// 晨雾白 / 深松黑页面背景
    static let bgCanvas = dynamicColor(lightHex: 0xF6F5F1, darkHex: 0x111413)

    /// 暖瓷卡片与面板表面
    static let bgSurface = dynamicColor(lightHex: 0xFFFFFF, darkHex: 0x1B1F1D)

    /// 主正文色（WCAG 对比度 > 14:1）
    static let inkPrimary = dynamicColor(lightHex: 0x1F2523, darkHex: 0xECEFEC)

    /// 次级文字色（加深浅色至 #5A6460，确保在晨雾白与渐变底上 WCAG 对比度 ≥ 5.5:1）
    static let inkSecondary = dynamicColor(lightHex: 0x5A6460, darkHex: 0x9FA8A4)

    /// 鼠尾草青强调色（标题、粗体强调、列表标记、可交互文字，对比度 ≥ 5.5:1）
    static let accentSage = dynamicColor(lightHex: 0x3A665D, darkHex: 0x8CC1B5)

    /// 松石绿（平稳状态点与氛围渐变）
    static let calmTurquoise = dynamicColor(lightHex: 0x6FAE9E, darkHex: 0x7CC2B0)

    /// 柔琥珀（关怀状态点、边框与渐变，全 App 替代警示红）
    static let careAmber = dynamicColor(lightHex: 0xC98A3A, darkHex: 0xE3B26E)

    /// 柔琥珀可读正文色（确保小字号文字对比度 ≥ 5.8:1）
    static let careAmberInk = dynamicColor(lightHex: 0x825314, darkHex: 0xF0C686)

    /// 细腻分隔线
    static let hairline = dynamicColor(
        lightHex: 0x000000, lightAlpha: 0.08,
        darkHex: 0xFFFFFF, darkAlpha: 0.10
    )

    static let calmGradientTint = dynamicColor(
        lightHex: 0x6FAE9E, lightAlpha: 0.12,
        darkHex: 0x7CC2B0, darkAlpha: 0.12
    )

    static let careGradientTint = dynamicColor(
        lightHex: 0xC98A3A, lightAlpha: 0.14,
        darkHex: 0xE3B26E, darkAlpha: 0.14
    )

    static let quoteNoteBackground = dynamicColor(
        lightHex: 0xC98A3A, lightAlpha: 0.08,
        darkHex: 0xE3B26E, darkAlpha: 0.10
    )

    static func summaryCardFill(attentionLevel: Int, reduceTransparency: Bool) -> AnyShapeStyle {
        if reduceTransparency {
            return AnyShapeStyle(bgSurface)
        }
        let endTint = (attentionLevel >= 1) ? careGradientTint : calmGradientTint
        return AnyShapeStyle(
            LinearGradient(
                colors: [bgSurface, endTint],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }
}
#endif
