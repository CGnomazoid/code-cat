import AppKit
import SwiftUI

/// The welcome guide's colors, one set for each one your pet can talk to.
struct Palette: Equatable {
    let fill: UInt32     // buttons, step numbers and icons, with white on top
    let deep: UInt32     // the lower edge of those
    let tint: UInt32     // small text and outlines, straight on the page
    let glow: UInt32     // the light behind your pet
    let second: UInt32   // a neighboring color, so the light isn't flat
    let page: UInt32     // the page itself

    /// Claude, ChatGPT and Siri wear the brand's orange, blue and violet (Brand.swift).
    init(_ b: Brain, dark: Bool) {
        page = dark ? 0x1D1C1F : 0xFBFAF9
        switch b {
        case .claude: (fill, deep, tint, glow, second) = (0xD2430F, 0xBE3A0E, dark ? 0xFF9D52 : 0xB83C0C, Brand.orange, Brand.gold)
        case .chatGPT: (fill, deep, tint, glow, second) = (0x2068F0, 0x1A54CC, dark ? 0x8AB4FF : 0x1B5CD6, Brand.blue, Brand.violet)
        case .siri: (fill, deep, tint, glow, second) = (0x8550DE, 0x6E3BC6, dark ? 0xC9A4FA : 0x7440CC, Brand.violet, Brand.blue)
        case .apple: (fill, deep, tint, glow, second) = (0xCE3467, 0xAE2355, dark ? 0xFF9BBB : 0xB92A59, 0xFF6F9C, Brand.gold)
        case .ollama: (fill, deep, tint, glow, second) = (0x56606F, 0x414A58, dark ? 0xC5CFDD : 0x48525F, 0x93A3B8, 0xC9D3DF)
        case .server: (fill, deep, tint, glow, second) = (0x0E7C76, 0x08625D, dark ? 0x6ED8CF : 0x0B6A65, 0x35BDB2, 0x9BDD7C)
        }
    }

    static func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var accent: Color { Self.color(tint) }
    var gradient: LinearGradient { LinearGradient(colors: [Self.color(fill), Self.color(deep)], startPoint: .top, endPoint: .bottom) }

    /// How well two colors stand apart, from 1 to 21. Text needs 4.5.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func light(_ h: UInt32) -> Double {
            let c = [h >> 16 & 255, h >> 8 & 255, h & 255].map { v -> Double in
                let x = Double(v) / 255
                return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        let (x, y) = (light(a), light(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

extension EnvironmentValues { @Entry var palette = Palette(.claude, dark: false) }

extension Brain {
    var icon: String {
        switch self {
        case .claude: "text.bubble.fill"
        case .chatGPT: "bubble.left.and.bubble.right.fill"
        case .siri: "waveform"
        case .apple: "sparkles"
        case .ollama: "laptopcomputer"
        case .server: "server.rack"
        }
    }
    /// A few words for its card.
    var short: String {
        switch self {
        case .claude, .chatGPT: usesWebsite ? "Opens the website" : "Opens its app"
        case .siri: "Opens its app"
        case .apple: "Built into your Mac"
        case .ollama: "Runs on your Mac"
        case .server: "Your own service"
        }
    }
    var notReady: String { app != nil || self == .ollama ? "Not installed" : self == .apple ? "Not turned on" : "Not set up" }
    var missing: String {
        switch self {
        case .claude, .chatGPT: "Get the \(name) app to have messages open there instead."
        case .ollama: "\(name) isn't on this Mac yet."
        case .siri: "The Siri app isn't on this Mac. It comes with newer versions of macOS."
        case .apple: "Turn on Apple Intelligence in System Settings, if your Mac has it."
        case .server: "It needs an address and a model first."
        }
    }
    /// Where to get it.
    var download: URL? {
        switch self {
        case .claude: URL(string: "https://claude.ai/download")
        case .chatGPT: PetMaker.download
        case .ollama: URL(string: "https://ollama.com/download")
        default: nil
        }
    }
}

/// Soft light from the top of the page.
struct Backdrop: View {
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            Palette.color(palette.page)
            RadialGradient(colors: [Palette.color(palette.glow).opacity(dark ? 0.34 : 0.30), Palette.color(palette.glow).opacity(0)],
                           center: UnitPoint(x: 0.42, y: -0.05), startRadius: 0, endRadius: 470)
            RadialGradient(colors: [Palette.color(palette.second).opacity(dark ? 0.16 : 0.26), Palette.color(palette.second).opacity(0)],
                           center: UnitPoint(x: 1, y: 0), startRadius: 0, endRadius: 360)
            // The blue corner every Code Cat picture has.
            RadialGradient(colors: [Palette.color(Brand.blue).opacity(dark ? 0.30 : 0.34), Palette.color(Brand.violet).opacity(dark ? 0.12 : 0.16), Palette.color(Brand.violet).opacity(0)],
                           center: .topLeading, startRadius: 0, endRadius: 380)
        }
        .accessibilityHidden(true)
    }
}

/// Where your pet stands: a lit disc and a bit of floor. The pet itself is the real one, in front of the window.
struct Spotlight: View {
    let size: Double
    var floor = WelcomeView.floor
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let disc = 78 * size + 10
        ZStack(alignment: .bottom) {
            Circle().fill(LinearGradient(colors: [Palette.color(palette.second).opacity(0.5), Palette.color(palette.glow).opacity(0.5)], startPoint: .top, endPoint: .bottom))
                .overlay { Circle().strokeBorder(.white.opacity(scheme == .dark ? 0.12 : 0.6), lineWidth: 1.5) }
                .frame(width: disc, height: disc).offset(y: 8 * size - floor)
            Ellipse().fill(.black.opacity(0.22)).frame(width: 56 * size, height: 8 * size).blur(radius: 2.5 * size)
                .offset(y: 3 * size - floor)
        }
        .accessibilityHidden(true)
    }
}

/// White icon on a rounded tile.
struct IconTile: View {
    let icon: String
    let palette: Palette
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: icon).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(palette.gradient, in: .rect(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// An assistant's own icon, where there is one: a PNG in Resources/assistant-icons named after it (claude.png, chatGPT.png,
/// siri.png, ollama.png, apple.png, server.png), then its app's icon if the app is on this Mac, then a glyph on a tile.
struct BrainIcon: View {
    let brain: Brain
    let palette: Palette
    var size: CGFloat = 36

    var body: some View {
        if let art = BrainArt.image(brain) {
            Image(nsImage: art).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: size, height: size).accessibilityHidden(true)
        } else { IconTile(icon: brain.icon, palette: palette, size: size) }
    }
}

@MainActor
enum BrainArt {
    private static var seen: [String: NSImage] = [:]   // by file, so a newly installed app still shows up

    static func image(_ b: Brain) -> NSImage? {
        if let u = Bundle.main.url(forResource: b.rawValue, withExtension: "png", subdirectory: "assistant-icons") {
            return kept(u.path) { NSImage(contentsOf: u) }
        }
        let siri = "/System/Applications/Siri.app"
        if b == .siri, FileManager.default.fileExists(atPath: siri) { return kept(siri) { NSWorkspace.shared.icon(forFile: siri) } }
        for id in b.iconApps {
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return kept(u.path) { NSWorkspace.shared.icon(forFile: u.path) } }
        }
        return nil
    }

    private static func kept(_ path: String, _ load: () -> NSImage?) -> NSImage? {
        if let i = seen[path] { return i }
        let i = load()
        seen[path] = i
        return i
    }
}

/// The guide's buttons: one filled for the main thing to do, the rest quiet.
struct GuideButton: ButtonStyle {
    var main = false
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.body.weight(main ? .semibold : .medium)).lineLimit(1)
            .padding(.horizontal, main ? 18 : 14).padding(.vertical, 7)
            .foregroundStyle(main ? .white : palette.accent)
            .background {
                if main { Capsule().fill(palette.gradient).shadow(color: Palette.color(palette.deep).opacity(0.3), radius: 5, y: 2) }
                else { Capsule().fill(palette.accent.opacity(0.13)) }
            }
            .contentShape(.capsule)
            .brightness(c.isPressed ? -0.08 : 0)
            .opacity(enabled ? 1 : 0.45)
    }
}

/// Rows and cards you can click. They light up a little under the pointer.
struct CardButton: ButtonStyle {
    var chosen = false
    @Environment(\.palette) private var palette
    @State private var over = false

    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .background { Panel(lit: over || c.isPressed, chosen: chosen) }
            .contentShape(.rect(cornerRadius: 14))
            .onHover { over = $0 }
    }
}

struct Panel: View {
    var lit = false
    var chosen = false
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark, shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        shape.fill(.white.opacity(dark ? (lit ? 0.12 : 0.07) : (lit ? 1 : 0.72)))
            .overlay { if chosen { shape.fill(palette.accent.opacity(0.10)) } }
            .overlay { shape.strokeBorder(chosen ? palette.accent : dark ? .white.opacity(0.10) : .black.opacity(0.08), lineWidth: chosen ? 2 : 1) }
            .shadow(color: .black.opacity(dark ? 0 : lit ? 0.10 : 0.05), radius: lit ? 8 : 4, y: 2)
    }
}

/// A text box that outlines itself in the guide's color while you type.
struct GuideField: TextFieldStyle {
    @Environment(\.palette) private var palette
    @FocusState private var typing: Bool

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.textFieldStyle(.plain).focused($typing)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(typing ? palette.accent : .primary.opacity(0.14), lineWidth: typing ? 2 : 1) }
    }
}

/// Everyone your pet can talk to, for the guide and for Settings.
struct BrainCards: View {
    @Binding var pick: Brain
    let ready: Set<Brain>
    var small = false
    /// One under the other, as a list beside the welcome guide's demo.
    var vertical = false
    @State private var open = false
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    /// Always the well-known three. Claude and ChatGPT work without their apps, through the website.
    static func main(_ ready: Set<Brain>) -> [Brain] { [.claude, .chatGPT, .siri] }
    /// The rest are tucked away unless one is chosen: they're missing, or fewer people use them.
    private var rest: [Brain] { [.apple, .ollama] }
    private var others: Bool { open || !Self.main(ready).contains(pick) }

    var body: some View {
        if vertical { list } else { grid }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Self.main(ready), id: \.self) { row($0) }
            if others {
                ForEach(rest, id: \.self) { row($0) }
                ServerLink(pick: $pick).padding(.top, 4).padding(.leading, 4)
            } else {
                Button { open = true } label: {
                    Label("Other options", systemImage: "chevron.down").font(.callout).foregroundStyle(.secondary).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.top, 4).padding(.leading, 4)
            }
        }
    }

    private func row(_ b: Brain) -> some View {
        let chosen = pick == b, able = ready.contains(b)
        return Button { pick = b } label: {
            HStack(spacing: 10) {
                BrainIcon(brain: b, palette: Palette(b, dark: scheme == .dark), size: 26).opacity(able || chosen ? 1 : 0.55)
                VStack(alignment: .leading, spacing: 1) {
                    Text(b.name).font(.headline).lineLimit(1).minimumScaleFactor(0.85)
                    Group {
                        if able { Text(b.short) } else { Label(b.notReady, systemImage: "exclamationmark.circle").labelIconToTitleSpacing(4) }
                    }
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if chosen { Image(systemName: "checkmark.circle.fill").font(.body).foregroundStyle(palette.accent) }
            }
            .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CardButton(chosen: chosen))
        .accessibilityLabel("\(b.name), \(able ? b.short : b.notReady)").accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var grid: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) { ForEach(Self.main(ready), id: \.self) { card($0) } }
            if others {
                let wide = rest.count == 3 ? 3 : 2
                ForEach(Array(stride(from: 0, to: rest.count, by: wide)), id: \.self) { i in
                    HStack(spacing: 10) { ForEach(rest[i..<min(i + wide, rest.count)], id: \.self) { card($0) } }
                }
                ServerLink(pick: $pick).padding(.top, 2)
            } else {
                Button { open = true } label: {
                    Label("Other options", systemImage: "chevron.down").font(.callout).foregroundStyle(.secondary).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.top, 2)
            }
        }
    }

    private func card(_ b: Brain) -> some View {
        let chosen = pick == b, able = ready.contains(b)
        return Button { pick = b } label: {
            VStack(alignment: .leading, spacing: small ? 6 : 8) {
                HStack(alignment: .top) {
                    BrainIcon(brain: b, palette: Palette(b, dark: scheme == .dark), size: small ? 28 : 36).opacity(able || chosen ? 1 : 0.55)
                    Spacer()
                    if chosen { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(palette.accent) }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(b.name).font(.headline).lineLimit(1).minimumScaleFactor(0.85)
                    Group {
                        if able { Text(b.short) } else { Label(b.notReady, systemImage: "exclamationmark.circle").labelIconToTitleSpacing(4) }
                    }
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(small ? 10 : 12).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CardButton(chosen: chosen))
        .accessibilityLabel("\(b.name), \(able ? b.short : b.notReady)").accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct ServerLink: View {
    @Binding var pick: Brain
    @Environment(\.palette) private var palette
    var body: some View {
        Button { pick = .server } label: {
            Label("Use another server", systemImage: pick == .server ? "checkmark.circle.fill" : "server.rack")
                .font(.callout).foregroundStyle(pick == .server ? palette.accent : .secondary).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(pick == .server ? .isSelected : [])
    }
}

/// Her size, from a tiny cat to a big one. She changes as it moves.
struct SizeSlider: View {
    static let sizes: [(name: String, scale: Double)] = [("Extra Small", 0.75), ("Small", 1), ("Medium", 1.5), ("Large", 2), ("Extra Large", 2.5)]
    let scale: Double
    let change: (Double) -> Void
    @Environment(\.palette) private var palette

    static func index(of scale: Double) -> Int { sizes.indices.min { abs(sizes[$0].scale - scale) < abs(sizes[$1].scale - scale) }! }

    var body: some View {
        let now = Self.index(of: scale)
        HStack(spacing: 12) {
            Image(systemName: "cat.fill").font(.system(size: 11)).foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: Binding(get: { Double(now) }, set: { let s = Self.sizes[Int($0.rounded())].scale; if s != scale { change(s) } }), in: 0...Double(Self.sizes.count - 1), step: 1) { Text("Size") }
                .labelsHidden().tint(palette.accent).accessibilityValue(Self.sizes[now].name)
            Image(systemName: "cat.fill").font(.system(size: 26)).foregroundStyle(palette.accent).accessibilityHidden(true)
        }
    }
}
