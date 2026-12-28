import SwiftUI

/// The Walnut look: pale walls, wooden bins, paper labels, one burnt-orange accent.
enum Theme {
    static let wall = Color(hex: "dfe2d8")!
    static let paper = Color(hex: "f1ead9")!
    static let ink = Color(hex: "231a14")!
    static let muted = Color(hex: "5b5247")!
    static let accent = Color(hex: "a8400f")!
    static let line = Color(hex: "b9bcae")!

    /// Futura ships with iOS. Sizes follow the person's text size setting.
    static func font(_ size: CGFloat, _ style: Font.TextStyle) -> Font {
        .custom("Futura-Medium", size: size, relativeTo: style)
    }
}

extension Color {
    init?(hex: String) {
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 0xff) / 255, green: Double(value >> 8 & 0xff) / 255,
                  blue: Double(value & 0xff) / 255)
    }
}

/// Walnut with a drawn grain.
struct Wood: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(hex: "7d4a2a")!, Color(hex: "643819")!]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            var random = SeededRandom(seed: 7)
            var x: CGFloat = 0
            while x < size.width {
                let width = CGFloat.random(in: 0.5...2.5, using: &random)
                let bend = CGFloat.random(in: -7...7, using: &random)
                let dark = Double.random(in: 0.05...0.24, using: &random)
                var grain = Path()
                grain.move(to: CGPoint(x: x, y: 0))
                grain.addQuadCurve(to: CGPoint(x: x + bend * 0.4, y: size.height),
                                   control: CGPoint(x: x + bend, y: size.height * 0.5))
                context.stroke(grain, with: .color(Color(hex: "281206")!.opacity(dark)), lineWidth: width)
                x += CGFloat.random(in: 3...12, using: &random)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The same "random" numbers every time, so the grain never jumps.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct PrimaryLabelStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(18, .headline))
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(minHeight: 50)
            .background(Theme.accent, in: .rect(cornerRadius: 3))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A quieter button, like a paper divider card.
struct PaperLabelStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(16, .headline))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(Theme.paper, in: .rect(cornerRadius: 3))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

extension ButtonStyle where Self == PaperLabelStyle {
    static var paperLabel: PaperLabelStyle { PaperLabelStyle() }
}

extension ButtonStyle where Self == PrimaryLabelStyle {
    static var primaryLabel: PrimaryLabelStyle { PrimaryLabelStyle() }
}
