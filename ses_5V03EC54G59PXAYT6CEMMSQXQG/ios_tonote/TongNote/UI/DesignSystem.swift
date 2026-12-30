import SwiftUI

enum TNColor {
    static let green = Color(hex: 0x1A9E5C)
    static let greenHover = Color(hex: 0x147A46)
    static let greenTint = Color(hex: 0xE6F4EC)
    static let greenTint2 = Color(hex: 0xCFE9D9)
    static let baiduBlue = Color(hex: 0x06A7FF)
    static let baiduDeep = Color(hex: 0x0084D6)
    static let baiduTint = Color(hex: 0xE5F5FF)
    static let background = Color(hex: 0xF5F5F7)
    static let sidebarBackground = Color(hex: 0xECECEF)
    static let panel = Color.white
    static let textPrimary = Color(hex: 0x1D1D1F)
    static let textSecondary = Color(hex: 0x48484A)
    static let textTertiary = Color(hex: 0x86868B)
    static let textQuaternary = Color(hex: 0xA1A1A6)
    static let line = Color(hex: 0xE0E0E4)
    static let lineSoft = Color(hex: 0xECECEF)
    static let lineHair = Color(hex: 0xF3F3F6)
    static let red = Color(hex: 0xE5484D)
    static let redTint = Color(hex: 0xFEF3F3)
    static let redLine = Color(hex: 0xF0A3A6)
    static let amber = Color(hex: 0xF5A623)
    static let amberTint = Color(hex: 0xFDF1DC)
    static let cardSelected = Color(hex: 0xF4FAF6)
    static let inputBackground = Color(hex: 0xF0F0F2)
    static let subtleBackground = Color(hex: 0xFAFAFB)
    static let statusTodo = Color(hex: 0xF66060)
    static let statusDoing = Color(hex: 0xFEB621)
    static let statusDone = Color(hex: 0x029B00)
    static let statusTerminated = Color(hex: 0x8A8A8A)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    init(hexString: String) {
        let value = hexString
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let parsed = UInt32(value, radix: 16) ?? 0x1D1D1F
        self.init(hex: parsed)
    }
}

struct TopBarDivider: View {
    var body: some View {
        Rectangle()
            .fill(TNColor.lineHair)
            .frame(height: 0.75)
    }
}

struct TNCardModifier: ViewModifier {
    var radius: CGFloat = 16
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func tnCard(radius: CGFloat = 16, padding: CGFloat = 16) -> some View {
        modifier(TNCardModifier(radius: radius, padding: padding))
    }
}

struct TNPillButtonStyle: ButtonStyle {
    var background: Color
    var foreground: Color
    var radius: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .background(background.opacity(configuration.isPressed ? 0.78 : 1))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
