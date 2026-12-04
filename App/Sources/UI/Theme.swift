import SwiftUI

/// Player TV brand colours.
enum Brand {
    static let ink = Color(hex: 0x0B1020)
    static let lagon = Color(hex: 0x1FC8A9)
    static let lagonDeep = Color(hex: 0x0A7A68)
    static let mint = Color(hex: 0x9DF2E2)
    static let danger = Color(hex: 0xDC2626)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

/// The three looks of the Android app: Day (7 h–16 h), Evening (17 h–20 h), Night, chosen by the hour or fixed
/// in Réglages. Same colours as Android (checked for contrast: text ≥ 4.5:1, icons and focus ≥ 3:1).
enum Ambiance: String, CaseIterable, Identifiable {
    case auto, day, evening, night
    var id: String { rawValue }

    func resolved(at date: Date = Date()) -> Ambiance {
        guard self == .auto else { return self }
        let h = Calendar.current.component(.hour, from: date)
        if (7...16).contains(h) { return .day }
        if (17...20).contains(h) { return .evening }
        return .night
    }
}

struct Palette {
    let isDark: Bool
    let background: Color
    let surface: Color
    let surfaceVariant: Color
    let onSurface: Color
    let onSurfaceVariant: Color
    let primary: Color
    let onPrimary: Color
    let selectedFill: Color
    let star: Color
    let seen: Color
    let inProgress: Color
    let error: Color

    static func of(_ a: Ambiance) -> Palette {
        switch a.resolved() {
        case .day, .auto:
            return Palette(isDark: false, background: Color(hex: 0xEDF0F4), surface: Color(hex: 0xF7F9FB),
                           surfaceVariant: Color(hex: 0xDEE4EB), onSurface: Color(hex: 0x121826),
                           onSurfaceVariant: Color(hex: 0x465162), primary: Color(hex: 0x0A7A68), onPrimary: .white,
                           selectedFill: Color(hex: 0xE0F2EE), star: Color(hex: 0xB26B00), seen: Color(hex: 0x1E8E3E),
                           inProgress: Color(hex: 0xB86E00), error: Color(hex: 0xC62828))
        case .evening:
            return Palette(isDark: false, background: Color(hex: 0xBFC6D0), surface: Color(hex: 0xCDD3DC),
                           surfaceVariant: Color(hex: 0xAFB7C3), onSurface: Color(hex: 0x131924),
                           onSurfaceVariant: Color(hex: 0x384152), primary: Color(hex: 0x06574B), onPrimary: .white,
                           selectedFill: Color(hex: 0xAFC9C5), star: Color(hex: 0x7A4A00), seen: Color(hex: 0x14632B),
                           inProgress: Color(hex: 0x7A4A00), error: Color(hex: 0x9F1D1D))
        case .night:
            return Palette(isDark: true, background: Color(hex: 0x0B1020), surface: Color(hex: 0x131A2B),
                           surfaceVariant: Color(hex: 0x1E273B), onSurface: Color(hex: 0xE8EDF6),
                           onSurfaceVariant: Color(hex: 0xA7B2C8), primary: Color(hex: 0x1FC8A9), onPrimary: Color(hex: 0x04201B),
                           selectedFill: Color(hex: 0x163A3A), star: Color(hex: 0xFFD166), seen: Color(hex: 0x34C759),
                           inProgress: Color(hex: 0xFFB300), error: Color(hex: 0xFF7A7A))
        }
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.of(.night)
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// The logo (the P whose bowl is a play button) and the name, for the top of the screens.
struct BrandMark: View {
    @Environment(\.palette) private var p
    var height: CGFloat = 26

    var body: some View {
        HStack(spacing: 8) {
            Image(p.isDark ? "LogoDark" : "LogoLight").resizable().scaledToFit().frame(height: height)
            (Text("Player ").foregroundColor(p.onSurface) + Text("TV").foregroundColor(p.primary))
                .font(.system(size: height * 0.72, weight: .heavy, design: .rounded))
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Player TV")
    }
}
