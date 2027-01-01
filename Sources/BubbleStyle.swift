import AppKit
import SwiftUI

/// The color of her thought and speech bubbles: a preset, one color, or two from the top left to the bottom right.
/// Whatever is picked, the words stay readable: they're dark or light to suit, and the color moves a little when neither would do.
enum BubbleStyle: Equatable {
    case preset(Preset), color(UInt32), gradient(UInt32, UInt32)

    enum Preset: String, CaseIterable {
        case codeCat, cream, white, sky, lilac, blush, sunset, twilight

        var name: String {
            switch self {
            case .codeCat: "Code Cat"
            case .cream: "Cream"
            case .white: "White"
            case .sky: "Sky"
            case .lilac: "Lilac"
            case .blush: "Blush"
            case .sunset: "Sunset"
            case .twilight: "Twilight"
            }
        }

        /// The brand's own colors, softened so there's something calm behind the words. In dark mode, the dark icon's.
        fileprivate func colors(dark: Bool) -> [UInt32] {
            switch self {
            case .codeCat: dark ? [0x1E3F9E, 0x543272, 0x6B3340, 0x8A3A18] : [0x9FC2FF, 0xDDC4F8, Brand.pink, 0xFFD08A, 0xFFB070]
            case .cream: dark ? Self.creamDark : Self.creamLight
            case .white: [0xFFFFFF]
            case .sky: dark ? [0x1F3F86] : [0xCFE0FF]
            case .lilac: dark ? [0x4B3273] : [0xE9DBFD]
            case .blush: dark ? [0x6B3340] : [0xFFDDD2]
            case .sunset: dark ? [0x7A4A12, 0x8F3413] : [0xFFDD9E, 0xFFAE7A]
            case .twilight: dark ? [0x1E3F9E, 0x5A3380] : [0xB4CFFF, 0xDDC4F8]
            }
        }
        private static let creamLight = BubbleArt.Look.light.fill, creamDark = BubbleArt.Look.dark.fill
    }

    func look(dark: Bool) -> BubbleArt.Look {
        switch self {
        case .preset(.cream): dark ? .dark : .light
        case .preset(let p): Self.look(p.colors(dark: dark))
        case .color(let c): Self.look([c])
        case .gradient(let a, let b): Self.look([a, b])
        }
    }

    /// For the waveform on her dark glass box: the picked colors, left to right, lightened where they'd be lost on it.
    /// Code Cat's are the brand's own, at full strength since no words sit on them.
    var wave: [UInt32] {
        let picked: [UInt32] = switch self {
        case .preset(.codeCat): [Brand.blue, Brand.violet, Brand.pink, Brand.gold, Brand.orange]
        case .preset(let p): p.colors(dark: false)
        case .color(let c): [c]
        case .gradient(let a, let b): [a, b]
        }
        return picked.map { c in
            var c = c
            while Palette.contrast(c, 0x303030) < 3.2 { c = Self.mix(c, 0xFFFFFF, 0.1) }
            return c
        }
    }

    // MARK: Colors

    static func mix(_ a: UInt32, _ b: UInt32, _ much: Double) -> UInt32 {
        [16, 8, 0].reduce(0 as UInt32) { all, s in
            let x = Double(a >> s & 255), y = Double(b >> s & 255)
            return all | UInt32((x + (y - x) * much).rounded()) << UInt32(s)
        }
    }

    /// Partway along the colors, from 0 to 1.
    static func color(_ all: [UInt32], at t: Double) -> UInt32 {
        guard all.count > 1 else { return all.first ?? 0xFFFFFF }
        let p = min(max(t, 0), 1) * Double(all.count - 1), i = min(Int(p), all.count - 2)
        return mix(all[i], all[i + 1], p - Double(i))
    }

    /// How well a color reads in the worst spot. In-between colors can be darker than both ends, so it looks along the way too.
    static func worst(_ ink: UInt32, on fill: [UInt32]) -> Double {
        let steps = fill.count == 1 ? 0 : 24
        return (0...steps).map { Palette.contrast(ink, color(fill, at: steps == 0 ? 0 : Double($0) / Double(steps))) }.min()!
    }

    static func look(_ picked: [UInt32]) -> BubbleArt.Look {
        let darkInk: UInt32 = Brand.ink, lightInk: UInt32 = 0xFFFFFF, enough = 4.6
        let onDark = worst(lightInk, on: picked) > worst(darkInk, on: picked), ink = onDark ? lightInk : darkInk
        var fill = picked, moved = 0.0
        // Black to white, say, has no ink that works all the way: move both toward the end the ink stands out from.
        while worst(ink, on: fill) < enough, moved < 1 {
            moved += 0.04
            fill = picked.map { mix($0, onDark ? 0 : 0xFFFFFF, moved) }
        }
        func readable(_ c: UInt32) -> UInt32 { worst(c, on: fill) >= 4.5 ? c : ink }
        return .init(line: onDark ? 0x140C08 : 0x2E1A12, fill: fill, shade: .mix(onDark ? 0 : 0x7A4A30, onDark ? 0.18 : 0.14), shine: .mix(0xFFFFFF, onDark ? 0.14 : 0.45),
                     ink: ink, softInk: readable(mix(ink, color(fill, at: 0.5), 0.25)), warning: readable(onDark ? 0xFFC9BA : 0x9A2413))
    }

    // MARK: Saving

    /// Which one is picked, and the last colors chosen for one's own, kept while a preset is on.
    static let key = "bubbleStyle", one = "bubbleColor", from = "bubbleFrom", to = "bubbleTo"
    static let ownColor = "color", ownGradient = "gradient"
    static let firstOne = Int(0xBFE8D2), firstFrom = Int(Brand.gold), firstTo = Int(0xFF9FB8)

    init(_ picked: String?, one: Int, from: Int, to: Int) {
        func hex(_ i: Int) -> UInt32 { UInt32(truncatingIfNeeded: i) & 0xFFFFFF }
        self = switch picked {
        case Self.ownColor: .color(hex(one))
        case Self.ownGradient: .gradient(hex(from), hex(to))
        default: .preset(picked.flatMap(Preset.init) ?? .codeCat)
        }
    }

    init(_ store: UserDefaults) {
        self.init(store.string(forKey: Self.key), one: store.object(forKey: Self.one) as? Int ?? Self.firstOne,
                  from: store.object(forKey: Self.from) as? Int ?? Self.firstFrom, to: store.object(forKey: Self.to) as? Int ?? Self.firstTo)
    }
}

/// The style in use. Bubbles that are open change with it.
@MainActor @Observable
final class BubblePaint {
    static let shared = BubblePaint()
    var style = BubbleStyle.preset(.codeCat)
    func load(_ store: UserDefaults) { style = BubbleStyle(store) }
}

/// In Settings > Pet: a sample bubble, the presets, and one's own color or two.
struct BubbleSettings: View {
    @AppStorage(BubbleStyle.key) private var picked = BubbleStyle.Preset.codeCat.rawValue
    @AppStorage(BubbleStyle.one) private var one = BubbleStyle.firstOne
    @AppStorage(BubbleStyle.from) private var from = BubbleStyle.firstFrom
    @AppStorage(BubbleStyle.to) private var to = BubbleStyle.firstTo
    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette

    private var style: BubbleStyle { BubbleStyle(picked, one: one, from: from, to: to) }

    var body: some View {
        Section {
            sample
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 10) {
                ForEach(BubbleStyle.Preset.allCases, id: \.self) { p in swatch(p.name, p.rawValue, .preset(p)) }
                swatch("Color", BubbleStyle.ownColor, .color(UInt32(one)), icon: "eyedropper")
                swatch("Gradient", BubbleStyle.ownGradient, .gradient(UInt32(from), UInt32(to)), icon: "slider.horizontal.3")
            }
            .padding(.vertical, 4)
            if picked == BubbleStyle.ownColor { ColorPicker("Bubble color", selection: color($one), supportsOpacity: false) }
            if picked == BubbleStyle.ownGradient {
                ColorPicker("Top left", selection: color($from), supportsOpacity: false)
                ColorPicker("Bottom right", selection: color($to), supportsOpacity: false)
            }
        } header: { Text("Bubbles") } footer: {
            Text("For thoughts and answers. The words turn dark or light to stay readable, and a color that's hard to read on is shifted a little.")
        }
        .onChange(of: style, initial: true) { BubblePaint.shared.style = style }
    }

    private var sample: some View {
        Text("Is that a treat I hear?").font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(Palette.color(style.look(dark: scheme == .dark).ink))
            .frame(width: 208, height: 48)
            .background { BubbleArtView(kind: .thought(CGRect(x: 30, y: 6, width: 208, height: 48), side: .bottom, at: 134), style: style).frame(width: 268, height: 90).offset(y: 15) }
            .padding(.top, 6).padding(.bottom, 32)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    private func swatch(_ name: String, _ id: String, _ s: BubbleStyle, icon: String? = nil) -> some View {
        let on = picked == id, look = s.look(dark: scheme == .dark)
        return Button { picked = id } label: {
            VStack(spacing: 4) {
                Circle().fill(LinearGradient(colors: look.fill.map(Palette.color), startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.color(look.ink)) } }
                    .overlay { Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 1) }
                    .frame(width: 30, height: 30).padding(3)
                    .overlay { if on { Circle().strokeBorder(palette.accent, lineWidth: 2) } }
                Text(name).font(.caption).foregroundStyle(on ? .primary : .secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func color(_ hex: Binding<Int>) -> Binding<Color> {
        Binding(get: { Palette.color(UInt32(hex.wrappedValue)) }, set: { c in
            guard let n = NSColor(c).usingColorSpace(.sRGB) else { return }
            hex.wrappedValue = [n.redComponent, n.greenComponent, n.blueComponent].reduce(0) { $0 << 8 | Int((min(max($1, 0), 1) * 255).rounded()) }
        })
    }
}
