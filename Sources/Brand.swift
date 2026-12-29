import AppKit
import SwiftUI

/// Code Cat's own colors, from tools/brand/colors.txt. The assistants' palettes (WelcomeLook.swift) are built from these,
/// darkened where white text goes on top: the kit's own blue, violet and oranges are too light for that.
enum Brand {
    static let blue: UInt32 = 0x347CFF, violet: UInt32 = 0xB07CF6, pink: UInt32 = 0xFFCEBE
    static let gold: UInt32 = 0xFFB83E, orange: UInt32 = 0xFF882C, deepOrange: UInt32 = 0xEE4C1E, ink: UInt32 = 0x20160F

    /// For AppKit, on dark cards.
    static let orangeOnDark = NSColor(srgbRed: 1, green: 0x88 / 255, blue: 0x2C / 255, alpha: 1)
}

/// The brand's backdrop: blue in the top corner, through violet and pink, to gold and orange. Deeper in dark mode, like the dark icon.
struct BrandBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    private static let light: [UInt32] = [Brand.blue, Brand.violet, Brand.pink, Brand.gold, Brand.orange, Brand.deepOrange]
    private static let dark: [UInt32] = [0x163EB3, 0x543272, 0x5C324E, 0x7F3F1B, 0x7B3C2E, 0xAF3E11]

    var body: some View {
        let c = (scheme == .dark ? Self.dark : Self.light).map(Palette.color)
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(stops: [.init(color: c[3], location: 0), .init(color: c[4], location: 0.7), .init(color: c[5], location: 1.15)], startPoint: .leading, endPoint: .bottomTrailing)
                glow(c[2], UnitPoint(x: 0.4, y: 0.3), max(w * 0.5, h * 0.8))
                glow(c[1].opacity(0.75), UnitPoint(x: 0.32, y: -0.6), max(w * 0.4, h * 0.6))
                glow(c[0], UnitPoint(x: 0, y: -0.2), max(w * 0.36, h * 0.6))
            }
        }
        .accessibilityHidden(true)
    }

    private func glow(_ c: Color, _ at: UnitPoint, _ reach: CGFloat) -> some View {
        RadialGradient(colors: [c, c.opacity(0)], center: at, startRadius: 0, endRadius: reach)
    }
}

/// Aster leaping after the pointer, with the app's name. At the top of Settings.
struct BrandBanner: View {
    let version: String
    @Environment(\.colorScheme) private var scheme

    private static func art(_ name: String) -> NSImage { Bundle.main.url(forResource: name, withExtension: "png").flatMap { NSImage(contentsOf: $0) } ?? NSImage() }
    private static let cat = art("aster-leaping"), pointer = art("leaping-cursor")

    var body: some View {
        HStack(spacing: 18) {
            Image(nsImage: Self.cat).resizable().interpolation(.high).scaledToFit().frame(height: 96)
                .shadow(color: .black.opacity(0.25), radius: 5, y: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text("Code Cat").font(.system(size: 28, weight: .bold, design: .rounded))
                Text("Version \(version)").font(.callout.weight(.medium))
            }
            .foregroundStyle(scheme == .dark ? .white : Palette.color(Brand.ink))
            Spacer(minLength: 0)
            Image(nsImage: Self.pointer).resizable().interpolation(.high).scaledToFit().frame(height: 34).offset(y: -20)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        // Out to the edge of the form's card. Forms on the Mac ignore row insets and row backgrounds.
        .background { BrandBackdrop().clipShape(.rect(cornerRadius: 12, style: .continuous)).padding(-10) }
        .accessibilityElement(children: .ignore).accessibilityLabel("Code Cat, version \(version)")
    }
}

/// A sidebar page's icon: white on a small tile in one of the brand's colors.
struct SidebarTile: View {
    let icon: String
    let colors: (UInt32, UInt32)

    var body: some View {
        Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 21, height: 21)
            .background(LinearGradient(colors: [Palette.color(colors.0), Palette.color(colors.1)], startPoint: .top, endPoint: .bottom),
                        in: .rect(cornerRadius: 5.5, style: .continuous))
    }
}

extension View {
    /// The one main button on a Settings page, filled with the same color as the guide's.
    func mainButton() -> some View { modifier(MainButton()) }
}

private struct MainButton: ViewModifier {
    @Environment(\.palette) private var palette
    func body(content: Content) -> some View { content.buttonStyle(.borderedProminent).tint(Palette.color(palette.fill)) }
}
