import SwiftUI
import UIKit

enum WhoopTheme {
    // True WHOOP OLED Obsidian surfaces
    static let bgPrimary = Color(hex: 0x050608)
    static let bgCard = Color(hex: 0x101318)
    static let bgCardBottom = Color(hex: 0x0B0E13)
    static let bgElevated = Color(hex: 0x171C24)
    static let borderSubtle = Color(hex: 0x242C37)
    static let divider = Color.white.opacity(0.06)

    // WHOOP Semantic Triad & Telemetry Colors
    static let recoveryGreen = Color(hex: 0x16EC06)
    static let recoveryYellow = Color(hex: 0xFFDE00)
    static let recoveryRed = Color(hex: 0xFF0026)
    static let strainBlue = Color(hex: 0x0093E7)
    static let sleepBlue = Color(hex: 0x7BA1BB)
    static let stressCyan = Color(hex: 0x24E0C5)

    // Sleep stage palette
    static let stageAwake = Color(hex: 0x8F9BA8)
    static let stageLight = Color(hex: 0x56A3DB)
    static let stageDeep = Color(hex: 0x2A60B8)
    static let stageREM = Color(hex: 0xA18CF5)

    // Heart rate zones
    static let zone1 = Color(hex: 0x7E8B99)
    static let zone2 = Color(hex: 0x3BA6E8)
    static let zone3 = Color(hex: 0x16EC06)
    static let zone4 = Color(hex: 0xFF9F0A)
    static let zone5 = Color(hex: 0xFF0026)

    // Text hierarchy
    static let textPrimary = Color(hex: 0xF5F7FA)
    static let textSecondary = Color(hex: 0x8A96A6)
    static let textMuted = Color(hex: 0x546070)

    static func color(for zone: RecoveryZone) -> Color {
        switch zone {
        case .green: return recoveryGreen
        case .yellow: return recoveryYellow
        case .red: return recoveryRed
        }
    }

    static func color(for hrZone: Int) -> Color {
        switch hrZone {
        case 1: return zone1
        case 2: return zone2
        case 3: return zone3
        case 4: return zone4
        case 5: return zone5
        default: return textMuted
        }
    }

    static func hapticLight() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private static let intFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.usesGroupingSeparator = true
        nf.groupingSeparator = ","
        nf.locale = Locale(identifier: "en_US")
        return nf
    }()

    static func formatInt(_ value: Int) -> String {
        intFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

struct WhoopHeaderModifier: ViewModifier {
    var color: Color = WhoopTheme.textSecondary
    var size: CGFloat = 10.5
    var preserveCase: Bool = false

    func body(content: Content) -> some View {
        Group {
            if preserveCase {
                content
            } else {
                content.textCase(.uppercase)
            }
        }
        .font(.system(size: size, weight: .bold))
        .tracking(1.6)
        .foregroundColor(color)
    }
}

struct WhoopMetricModifier: ViewModifier {
    var size: CGFloat = 28
    var weight: Font.Weight = .semibold
    var color: Color = WhoopTheme.textPrimary

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: weight).width(.condensed))
            .monospacedDigit()
            .tracking(-0.2)
            .foregroundColor(color)
    }
}

struct WhoopRowTitleModifier: ViewModifier {
    var size: CGFloat = 13.5
    var color: Color = WhoopTheme.textPrimary

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .medium))
            .tracking(0)
            .foregroundColor(color)
    }
}

struct WhoopCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    var padding: CGFloat = 16
    var accent: Color? = nil

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                LinearGradient(
                    colors: [
                        accent != nil ? accent!.opacity(0.07) : WhoopTheme.bgCard,
                        WhoopTheme.bgCardBottom
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .background(WhoopTheme.bgCard)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                (accent ?? Color.white).opacity(accent != nil ? 0.28 : 0.09),
                                Color.white.opacity(0.025)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.85
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.38), radius: 10, x: 0, y: 5)
    }
}

extension View {
    func whoopHeader(color: Color = WhoopTheme.textSecondary, size: CGFloat = 10.5, preserveCase: Bool = false) -> some View {
        modifier(WhoopHeaderModifier(color: color, size: size, preserveCase: preserveCase))
    }

    func whoopMetric(size: CGFloat = 28, weight: Font.Weight = .semibold, color: Color = WhoopTheme.textPrimary) -> some View {
        modifier(WhoopMetricModifier(size: size, weight: weight, color: color))
    }

    func whoopRowTitle(size: CGFloat = 13.5, color: Color = WhoopTheme.textPrimary) -> some View {
        modifier(WhoopRowTitleModifier(size: size, color: color))
    }

    func whoopCard(cornerRadius: CGFloat = 16, padding: CGFloat = 16, accent: Color? = nil) -> some View {
        modifier(WhoopCardModifier(cornerRadius: cornerRadius, padding: padding, accent: accent))
    }
}

/// Signature WHOOP centered `< TODAY >` date capsule switcher.
struct WhoopDateSelectorPill: View {
    @ObservedObject var store: LocalHealthStore

    private var isToday: Bool {
        store.selectedDateKey == DateKeyFormatter.key(for: Date())
    }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                WhoopTheme.hapticLight()
                store.switchDate(byDays: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(WhoopTheme.textSecondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Text(DateKeyFormatter.displayLabel(for: store.selectedDateKey))
                .font(.system(size: 11, weight: .bold))
                .tracking(1.6)
                .foregroundColor(WhoopTheme.textPrimary)
                .frame(minWidth: 68)

            Button {
                WhoopTheme.hapticLight()
                store.switchDate(byDays: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(isToday ? WhoopTheme.textMuted.opacity(0.32) : WhoopTheme.textSecondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isToday)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(WhoopTheme.bgCard.opacity(0.92))
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
        )
        .clipShape(Capsule())
    }
}

/// Signature WHOOP colored score badge pill for My Day & Activity rows.
struct WhoopScoreBadge: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
            }
            Text(text)
                .font(.system(size: 14, weight: .semibold).width(.condensed))
                .monospacedDigit()
        }
        .foregroundColor(WhoopTheme.bgPrimary)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Unified LIVE / STOP sensor pill reused identically across Blood Oxygen (SpO₂) and Stress Monitor.
struct WhoopLiveBadge: View {
    let isActive: Bool
    var activeColor: Color = WhoopTheme.recoveryGreen
    var readoutText: String? = nil
    var readoutUnit: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            WhoopTheme.hapticLight()
            action()
        } label: {
            HStack(spacing: 6) {
                if let readout = readoutText {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(readout)
                            .font(.system(size: 16, weight: .semibold).width(.condensed))
                            .monospacedDigit()
                            .foregroundColor(WhoopTheme.textPrimary)
                        if let unit = readoutUnit {
                            Text(unit)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(WhoopTheme.textSecondary)
                        }
                    }
                }

                HStack(spacing: 4) {
                    Circle()
                        .fill(isActive ? activeColor : WhoopTheme.textMuted)
                        .frame(width: 5.5, height: 5.5)
                    Text(isActive ? "STOP" : "LIVE")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.1)
                        .foregroundColor(isActive ? activeColor : WhoopTheme.textSecondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(WhoopTheme.bgElevated)
            .overlay(
                Capsule()
                    .stroke(isActive ? activeColor.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 0.8)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
