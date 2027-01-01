import AppKit
import SwiftUI

/// The skin tone of the hand that pets Astra and picks any pet up. `drawn` leaves the art alone; the rest are the five emoji tones.
enum Hand: String, CaseIterable {
    case drawn, light, mediumLight, medium, mediumDark, dark

    init(_ store: UserDefaults) { self = store.string(forKey: "hand").flatMap(Hand.init) ?? .drawn }

    var name: String {
        switch self {
        case .drawn: "Original"
        case .light: "Light"
        case .mediumLight: "Medium light"
        case .medium: "Medium"
        case .mediumDark: "Medium dark"
        case .dark: "Dark"
        }
    }

    /// Most of the skin has this color, so the swatches use it too.
    var color: UInt32 { ramp[5] }

    /// Skin from its darkest lines to its nails and shine, at the brightness levels in `steps`.
    /// They all start out the same, so the skin runs into the brown outline without a halo.
    private var ramp: [UInt32] {
        switch self {
        case .drawn: [0x53362C, 0x69473A, 0x956C5A, 0xB8846E, 0xD69D84, 0xECB598, 0xF8CFB8, 0xFFECDA] // measured from the art
        case .light: [0x53362C, 0x7D5648, 0xAC8270, 0xD0A38F, 0xE8C0AC, 0xF8DAC8, 0xFDE9DC, 0xFFF5EE]
        case .mediumLight: [0x53362C, 0x714F3C, 0x9C7356, 0xC0926F, 0xD9AC88, 0xEDC6A2, 0xF8DBBE, 0xFEEED8]
        case .medium: [0x53362C, 0x684636, 0x8A6049, 0xA6775A, 0xBD8B69, 0xD0A07A, 0xE4BB99, 0xF3D6BB]
        case .mediumDark: [0x53362C, 0x5C3C2E, 0x704933, 0x84583C, 0x976645, 0xAA7752, 0xCE9F7D, 0xE6C0A2]
        case .dark: [0x53362C, 0x54362B, 0x58382B, 0x5E3C2E, 0x6B4533, 0x815741, 0xB0846E, 0xD4AC98]
        }
    }
    private static let steps = [55, 80, 115, 145, 170, 192, 215, 240]

    /// The ramp for every brightness from 0 to 255, three numbers each.
    private var table: [Float] {
        let r = ramp.map { h in [16, 8, 0].map { Float(h >> $0 & 255) } }
        return (0..<256).flatMap { l -> [Float] in
            guard let n = Self.steps.firstIndex(where: { $0 >= l }) else { return r[7] }
            guard n > 0 else { return r[0] }
            let t = Float(l - Self.steps[n - 1]) / Float(Self.steps[n] - Self.steps[n - 1])
            return (0..<3).map { r[n - 1][$0] + (r[n][$0] - r[n - 1][$0]) * t }
        }
    }

    // MARK: Painting

    static let width = 1536, height = 1040
    /// Where the hand's skin is: petting.png's four rows, then the last row of moments.png. Her ears are nearly the same
    /// color, so this is a picture of its own (hand-mask.png). It leaves out the outline and all of her.
    static let skin: [Bool] = {
        var a = [UInt8](repeating: 0, count: width * height)
        guard let u = Bundle.main.url(forResource: "hand-mask", withExtension: "png"), let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let i = CGImageSourceCreateImageAtIndex(s, 0, nil), i.width == width, i.height == height else { return [] }
        a.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return a.map { $0 > 127 }
    }()

    /// Recolors the skin in a sheet. `shift` is how many rows of pixels the sheet sits above its part of the mask.
    /// A picture with nothing but the hand in it needs no mask.
    func paint(_ c: CGContext, shift: Int = 0, handOnly: Bool = false) {
        let skin = Self.skin
        guard self != .drawn, handOnly || (!skin.isEmpty && c.width == Self.width), let px = c.data?.assumingMemoryBound(to: UInt8.self) else { return }
        let from = Hand.drawn.table, to = table
        for y in 0..<c.height where handOnly || (0..<Self.height).contains(y + shift) {
            for x in 0..<c.width where handOnly || skin[(y + shift) * Self.width + x] {
                let p = px + y * c.bytesPerRow + x * 4, a = Float(p[3])
                guard a > 0 else { continue }
                let v = (Float(p[0]) * 255 / a, Float(p[1]) * 255 / a, Float(p[2]) * 255 / a)
                let light = min(255, 0.299 * v.0 + 0.587 * v.1 + 0.114 * v.2), l = Int(light) * 3
                // Keeps some of each spot's own color: pink knuckles, freckles. All of it next to the outline.
                let own = 1 - 0.5 * min(1, max(0, (light - 55) / 55))
                func mix(_ v: Float, _ k: Int) -> UInt8 { UInt8(min(a, max(0, (to[l + k] + own * (v - from[l + k])) * a / 255)).rounded()) }
                p[0] = mix(v.0, 0); p[1] = mix(v.1, 1); p[2] = mix(v.2, 2)
            }
        }
    }
}

/// The row in Settings.
struct HandPicker: View {
    @AppStorage("hand") private var hand = Hand.drawn
    let changed: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 9) {
            Text("Hand")
            Spacer()
            ForEach(Hand.allCases, id: \.self) { h in
                let on = h == hand
                Button { hand = h; changed() } label: {
                    Circle().fill(Palette.color(h.color))
                        .overlay { Circle().strokeBorder(.primary.opacity(0.2), lineWidth: 1) }
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(h == .dark || h == .mediumDark ? .white : .black.opacity(0.75)) } }
                        .frame(width: 22, height: 22)
                        .padding(3)
                        .overlay { if on { Circle().strokeBorder(palette.accent, lineWidth: 2) } }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .help(h.name)
                .accessibilityLabel(h.name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Hand that pets and carries")
    }
}

extension Pet {
    /// After a new choice: recolors the hand, then it strokes her back once to show it.
    func handChanged() {
        let h = Hand(store)
        sprites.paint(h); beforePreview?.paint(h)
        guard !hidden, !carried, !dragging, run == nil, bar.mode != .compose, !(anim != nil && loops), let pat = sprites.pat else { return }
        act("a pat", pat)
    }
}
