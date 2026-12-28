// SPDX-License-Identifier: LicenseRef-MITNC-1.1-NoClaude
// Copyright (c) 2026 AtomGradient. All rights reserved.

#if os(iOS)
import SwiftUI
#if canImport(WatchHealthCore)
import WatchHealthCore
#endif

struct GreetingHeader: View {
    let guardianState: PhoneGuardianState
    let wristWearState: WristWearState
    let activeUnexpiredBioLoci: Int
    let onTapStatus: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11:
            return "早上好"
        case 11..<14:
            return "中午好"
        case 14..<18:
            return "下午好"
        case 18..<23:
            return "晚上好"
        default:
            return "夜深了"
        }
    }

    private var localizedDateText: String {
        Date().formatted(
            Date.FormatStyle(locale: Locale(identifier: "zh_CN"))
                .month(.defaultDigits)
                .day(.defaultDigits)
                .weekday(.wide)
        )
    }

    private var statusPresentation: (label: String, dotColor: Color, textColor: Color) {
        switch guardianState {
        case .waitingFirstSync:
            return ("等待手表首次同步", PulseTheme.inkSecondary.opacity(0.55), PulseTheme.inkSecondary)
        case .rejected:
            return ("同步需要留意", PulseTheme.careAmber, PulseTheme.careAmberInk)
        case .synced:
            switch wristWearState {
            case .charging:
                return ("手表充电中", PulseTheme.inkSecondary.opacity(0.65), PulseTheme.inkSecondary)
            case .offWrist:
                return ("手表未佩戴", PulseTheme.inkSecondary.opacity(0.65), PulseTheme.inkSecondary)
            case .onWrist:
                return ("在腕守护中", PulseTheme.calmTurquoise, PulseTheme.inkPrimary)
            case .unknown:
                if activeUnexpiredBioLoci > 0 {
                    return ("守护中", PulseTheme.calmTurquoise, PulseTheme.inkPrimary)
                } else {
                    return ("暂无近期在腕记录", PulseTheme.inkSecondary.opacity(0.55), PulseTheme.inkSecondary)
                }
            }
        }
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                titleStack
                statusCapsuleButton
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    titleStack
                    Spacer(minLength: 8)
                    statusCapsuleButton
                }
                VStack(alignment: .leading, spacing: 12) {
                    titleStack
                    statusCapsuleButton
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var titleStack: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(greetingText)
                .font(.largeTitle.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(PulseTheme.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text(localizedDateText)
                .font(.subheadline)
                .foregroundStyle(PulseTheme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusCapsuleButton: some View {
        let info = statusPresentation
        return Button(action: onTapStatus) {
            HStack(spacing: 8) {
                Circle()
                    .fill(info.dotColor)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)

                Text(info.label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(info.textColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minWidth: 44, minHeight: 44)
            .background(PulseTheme.bgSurface, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(PulseTheme.hairline, lineWidth: 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("守护状态：\(info.label)，点按查看隐私与本地记忆状态")
    }
}
#endif
