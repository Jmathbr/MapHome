import SwiftUI
import UIKit

private extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: alpha
        )
    }
}

extension Color {
    init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(uiColor: UIColor(hex: hex, alpha: alpha))
    }

    /// Cor que acompanha o tema claro ou escuro.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

/// Tema Trena: petróleo e amarelo.
enum Theme {
    static let ink = Color(light: 0x15252b, dark: 0xeef2f1)
    static let muted = Color(light: 0x52636a, dark: 0xa9b7bb)
    static let card = Color(light: 0xffffff, dark: 0x203138)
    static let paper = Color(light: 0xedf0ef, dark: 0x111b1f)
    static let hero = Color(light: 0x17323a, dark: 0x1b3a43)
    static let mark = Color(light: 0xb98500, dark: 0xffcb2e)
    static let error = Color(light: 0xb3261e, dark: 0xff9c92)
    static let link = Color(light: 0x137a80, dark: 0x5cc9cd)
    static let tape = Color(hex: 0xffcb2e)
    static let onTape = Color(hex: 0x15252b)
    static let teal = Color(hex: 0x137a80)
    static let gone = Color(hex: 0xe02f35)
    static let new = Color(hex: 0x24965a)
    static let soft = ink.opacity(0.08)
    static let edge = ink.opacity(0.11)

    /// Números com cara de cota.
    static func number(_ size: CGFloat) -> Font { .custom("DINAlternate-Bold", size: size) }
}

/// Cores fixas da planta, para o desenho sair igual na tela, no PDF e na imagem.
struct PlanPalette: Equatable {
    var background: Color
    var grid: Color
    var floor: Color
    var wall: Color
    var muted: Color
    var mark: Color
    var error: Color
    var background3D: UInt32

    static let light = PlanPalette(
        background: Color(hex: 0xf7f9f8), grid: Color(hex: 0xd3dad9, alpha: 0.6), floor: Color(hex: 0xffffff),
        wall: Color(hex: 0x15252b), muted: Color(hex: 0x52636a), mark: Color(hex: 0xb98500),
        error: Color(hex: 0xb3261e), background3D: 0xccd7d6
    )
    static let dark = PlanPalette(
        background: Color(hex: 0x17252a), grid: Color(hex: 0x3a4f57, alpha: 0.6), floor: Color(hex: 0x203138),
        wall: Color(hex: 0xeef2f1), muted: Color(hex: 0xa9b7bb), mark: Color(hex: 0xffcb2e),
        error: Color(hex: 0xff9c92), background3D: 0x0b1316
    )
    static let print = PlanPalette(
        background: Color(hex: 0xffffff), grid: Color(hex: 0xffffff, alpha: 0), floor: Color(hex: 0xf5f5f5),
        wall: Color(hex: 0x000000), muted: Color(hex: 0x444444), mark: Color(hex: 0x555555),
        error: Color(hex: 0xb3261e), background3D: 0xffffff
    )

    static func screen(_ scheme: ColorScheme) -> PlanPalette { scheme == .dark ? .dark : .light }
}

// MARK: - Peças

extension View {
    func glass(_ radius: CGFloat) -> some View {
        background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.edge)
            }
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    func cardSurface(_ radius: CGFloat = 20) -> some View {
        background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.edge)
            }
    }

    func sheetStyle() -> some View {
        presentationBackground(Theme.paper)
            .presentationCornerRadius(32)
            .presentationDragIndicator(.visible)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Botão amarelo principal.
struct MainButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(isEnabled ? Theme.onTape : Theme.muted)
            .background(isEnabled ? Theme.tape : Theme.soft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct PlainWideStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(Theme.ink)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Botão redondo de vidro.
struct RoundButton: View {
    let icon: String
    let label: String
    var isOn = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            RoundIcon(icon: icon, isOn: isOn).opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

struct RoundIcon: View {
    let icon: String
    var isOn = false

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isOn ? Theme.onTape : Theme.ink)
            .frame(width: 44, height: 44)
            .background(isOn ? Theme.tape : Color.clear, in: Circle())
            .glass(22)
    }
}

/// Seletor com a marca que desliza.
struct SlidingPicker<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { option in
                let isOn = option.0 == selection
                Button {
                    withAnimation(.spring(duration: 0.3)) { selection = option.0 }
                } label: {
                    Text(option.1)
                        .font(.system(size: 15, weight: isOn ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isOn ? Theme.ink : Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.card)
                                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "marca", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Fita de trena, no pé do cartão em destaque.
struct TapeStrip: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.tape))
            var x: CGFloat = 0
            var step = 0
            while x < size.width {
                let isLong = step % 5 == 0
                let mark = CGRect(x: x, y: 0, width: isLong ? 2 : 1, height: size.height * (isLong ? 0.85 : 0.45))
                context.fill(Path(mark), with: .color(Theme.onTape))
                x += 10
                step += 1
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// Medida corrigida: parece uma cota normal, com um traço fino embaixo.
struct MeasureText: View {
    let value: Double?
    let isCorrected: Bool

    var body: some View {
        Text(value.map { Format.number($0) } ?? "–")
            .overlay(alignment: .bottom) {
                if isCorrected {
                    Rectangle().fill(Theme.mark).frame(height: 1.5).offset(y: 1)
                }
            }
            .accessibilityHint(isCorrected ? "Medida corrigida por você" : "")
    }
}

/// Aviso curto que some sozinho.
struct Toast: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.card)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 24)
    }
}
