import SwiftUI

enum WhoopTheme {
    // Core WHOOP Obsidian surfaces
    static let bgPrimary = Color(hex: 0x0A0D10)
    static let bgCard = Color(hex: 0x14191F)
    static let bgElevated = Color(hex: 0x1C232B)
    static let borderSubtle = Color(hex: 0x26303B)

    // WHOOP Triad Colors
    static let recoveryGreen = Color(hex: 0x16EC06)
    static let recoveryYellow = Color(hex: 0xFFDE00)
    static let recoveryRed = Color(hex: 0xFF0026)
    static let strainBlue = Color(hex: 0x0093E7)
    static let sleepBlue = Color(hex: 0x7BA1BB)

    // Sleep stage palette
    static let stageAwake = Color(hex: 0x9AA6B2)
    static let stageLight = Color(hex: 0x5BA4D9)
    static let stageDeep = Color(hex: 0x2B63B8)
    static let stageREM = Color(hex: 0x9E8DF2)

    // Heart rate zones
    static let zone1 = Color(hex: 0x8E9AA7)
    static let zone2 = Color(hex: 0x3BA6E8)
    static let zone3 = Color(hex: 0x16EC06)
    static let zone4 = Color(hex: 0xFF9F0A)
    static let zone5 = Color(hex: 0xFF0026)

    // Text hierarchy
    static let textPrimary = Color(hex: 0xFFFFFF)
    static let textSecondary = Color(hex: 0x8E9AA7)
    static let textMuted = Color(hex: 0x5A6673)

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
    var size: CGFloat = 11
    var preserveCase: Bool = false

    func body(content: Content) -> some View {
        Group {
            if preserveCase {
                content
            } else {
                content.textCase(.uppercase)
            }
        }
        .font(.system(size: size, weight: .semibold))
        .tracking(1.4)
        .foregroundColor(color)
    }
}

struct WhoopMetricModifier: ViewModifier {
    var size: CGFloat = 28
    var weight: Font.Weight = .bold
    var color: Color = WhoopTheme.textPrimary

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
            .foregroundColor(color)
    }
}

struct WhoopCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(WhoopTheme.bgCard)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(WhoopTheme.borderSubtle.opacity(0.85), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension View {
    func whoopHeader(color: Color = WhoopTheme.textSecondary, size: CGFloat = 11, preserveCase: Bool = false) -> some View {
        modifier(WhoopHeaderModifier(color: color, size: size, preserveCase: preserveCase))
    }

    func whoopMetric(size: CGFloat = 28, weight: Font.Weight = .bold, color: Color = WhoopTheme.textPrimary) -> some View {
        modifier(WhoopMetricModifier(size: size, weight: weight, color: color))
    }

    func whoopCard(cornerRadius: CGFloat = 16, padding: CGFloat = 16) -> some View {
        modifier(WhoopCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
