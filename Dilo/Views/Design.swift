import SwiftUI

extension Color {
    static let ink = Color(white: 18.0 / 255)
    static let surface = Color(white: 0.135)
    static let muted = Color(white: 0.68)
    static let hairline = Color.white.opacity(0.105)
    static let incomplete = Color(red: 1, green: 0.39, blue: 0.4)
    static let complete = Color(red: 0.28, green: 0.86, blue: 0.52)
}
extension Band {
    var color: Color {
        switch self {
        case .a1: Color(red: 0.35, green: 0.83, blue: 0.96)
        case .a2: Color(red: 0.28, green: 0.87, blue: 0.71)
        case .b1: Color(red: 1.0, green: 0.78, blue: 0.36)
        case .b2: Color(red: 1.0, green: 0.54, blue: 0.34)
        case .c1: Color(red: 0.79, green: 0.63, blue: 1)
        }
    }
}

struct Badge: View {
    let band: Band
    var size: CGFloat = 42
    var body: some View {
        Text(band.rawValue)
            .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
            .foregroundStyle(band.color).frame(width: size, height: size)
            .background(band.color.opacity(0.14), in: Circle())
            .overlay(Circle().strokeBorder(band.color.opacity(0.65), lineWidth: 1.2))
    }
}

struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.93 : 1)
            .opacity(configuration.isPressed ? 0.74 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct RoundButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 46
    var active = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.41, weight: .medium))
                .foregroundStyle(active ? Color.ink : .white)
                .frame(width: size, height: size)
                .background(active ? Color.white : .surface, in: Circle())
                .overlay(Circle().strokeBorder(Color.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(Press()).accessibilityLabel(Text(label))
    }
}

struct DictionaryGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3).stroke(lineWidth: 1.65)
                .frame(width: 20, height: 23)
            Path { path in
                path.move(to: CGPoint(x: 4, y: 20))
                path.addQuadCurve(to: CGPoint(x: 7, y: 17.8), control: CGPoint(x: 4.5, y: 17.8))
                path.addLine(to: CGPoint(x: 24, y: 17.8))
            }.stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).frame(width: 28, height: 26)
            Text(verbatim: "ABC").font(.system(size: 7.6, weight: .heavy, design: .rounded))
                .tracking(0.15).offset(y: -2.3)
        }.frame(width: 28, height: 28)
    }
}

struct PanelBar<Leading: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let close: String
    @ViewBuilder var leading: () -> Leading
    var body: some View {
        HStack(spacing: 8) {
            leading().frame(width: 44)
            Text(title).font(.headline).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.72).frame(maxWidth: .infinity)
            RoundButton(symbol: "xmark", label: close, size: 44) { dismiss() }
        }.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
    }
}
