import SwiftUI

extension Color {
    init(_ hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

enum Ink {
    static let primary = Color(0x1C2840)
    static let muted = Color(0x606E84)
    static let faint = Color(0x808BA0)
    static let blue = Color(0x4265E3)
    static let selected = Color(0xE6EDFE)
    static let rail = Color(0xF5F7FB)
    static let canvas = Color(0xFCFDFF)
    static let rule = primary.opacity(0.10)
    static let good = Color(0x29856C)
    static let accent = LinearGradient(colors: [Color(0x587AF5), Color(0x3E5ED9)], startPoint: .top, endPoint: .bottom)
}
enum TypeScale {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .serif) }
    static let label = Font.system(size: 14, weight: .medium)
    static let body = Font.system(size: 15)
    static let small = Font.system(size: 12, weight: .medium)
}
enum Layout {
    static let rail: CGFloat = 224
    static let column: CGFloat = 680
    static let card: CGFloat = 16
    static let pill: CGFloat = 10
}

struct Bloom: View {
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { i in
                Ellipse()
                    .fill(LinearGradient(colors: [Color(0x9EE4FF), Color(0x598AFF), Color(0x644BDD)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size * 0.245, height: size * 0.48)
                    .rotationEffect(.degrees(27))
                    .offset(y: -size * 0.276)
                    .rotationEffect(.degrees(Double(i) * 30))
                    .blendMode(.multiply)
            }
        }.frame(width: size, height: size).compositingGroup().accessibilityHidden(true)
    }
}

struct AppTile: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 188, style: .continuous)
                .fill(LinearGradient(colors: [.white, Color(0xDEEDFF)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 188, style: .continuous).stroke(.white, lineWidth: 6))
                .frame(width: 830, height: 830).shadow(color: .black.opacity(0.22), radius: 23, y: 18)
            Bloom(size: 650)
        }.frame(width: 1024, height: 1024)
    }
}

struct HoverStyle: ButtonStyle {
    var fill: Color = Ink.primary.opacity(0.065)
    var radius: CGFloat = Layout.pill
    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, fill: fill, radius: radius)
    }
    struct Surface: View {
        let configuration: ButtonStyleConfiguration
        let fill: Color
        let radius: CGFloat
        @State private var hovering = false
        @Environment(\.isEnabled) var enabled
        var body: some View {
            configuration.label.contentShape(Rectangle())
                .background(hovering ? fill : Color.clear, in: RoundedRectangle(cornerRadius: radius))
                .opacity(!enabled ? 0.46 : configuration.isPressed ? 0.65 : 1)
                .onHover { hovering = $0 }
        }
    }
}

struct IconButton: View {
    let icon: String
    let title: String
    var size: CGFloat = 15
    let action: () -> Void
    init(_ icon: String, _ title: String, size: CGFloat = 15, action: @escaping () -> Void) {
        self.icon = icon; self.title = title; self.size = size; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .medium)).frame(width: 30, height: 30)
        }.buttonStyle(HoverStyle(radius: 8)).help(title).accessibilityLabel(title)
    }
}

struct Primary: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(TypeScale.label).foregroundStyle(.white)
            .padding(.horizontal, 15).frame(height: 36)
            .background(Ink.accent, in: RoundedRectangle(cornerRadius: Layout.pill))
            .shadow(color: Ink.blue.opacity(0.18), radius: 3, y: 2)
            .opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.45)
    }
}

extension View {
    func card(radius: CGFloat = Layout.card) -> some View {
        background(.white, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Ink.rule))
    }
    func captionStyle() -> some View {
        font(TypeScale.small).foregroundStyle(Ink.muted)
    }
}

struct Empty: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 11) {
            Image(systemName: icon).font(.system(size: 25)).foregroundStyle(Ink.blue)
                .frame(width: 60, height: 60).background(Ink.selected, in: Circle())
            Text(title).font(TypeScale.display(23))
            Text(detail).foregroundStyle(Ink.muted).font(.system(size: 14)).lineSpacing(3).multilineTextAlignment(.center).frame(maxWidth: 340)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
