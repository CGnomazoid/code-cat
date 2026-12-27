import SwiftUI

/// Whether a pet is a she or a he. Chosen when it's made, with two little symbols and no pronoun words,
/// and changed later in Settings > Pet. Aster is a she, and so is any pet nobody has set.
enum Gender: String, CaseIterable {
    case female, male

    static let unset = Gender.female

    /// The pet's own words: "She jumps", "pet her", "her ears", "by herself".
    var she: String { self == .female ? "she" : "he" }
    var her: String { self == .female ? "her" : "him" }
    var hers: String { self == .female ? "her" : "his" }
    var herself: String { self == .female ? "herself" : "himself" }
    var She: String { self == .female ? "She" : "He" }
    var Hers: String { self == .female ? "Her" : "His" }

    /// Text presentation, so they never turn into emoji.
    var symbol: String { self == .female ? "\u{2640}\u{FE0E}" : "\u{2642}\u{FE0E}" }
    var name: String { self == .female ? "Female" : "Male" }
    /// For the prompts that ask an AI to write or draw the pet.
    var kind: String { self == .female ? "a girl" : "a boy" }

    /// Kept by sheet path, like the names. "" is Aster.
    private static let key = "petGenders"

    static func of(_ path: String?, in store: UserDefaults) -> Gender {
        (store.dictionary(forKey: key)?[path ?? ""] as? String).flatMap(Gender.init) ?? unset
    }
    static func isSet(_ path: String?, in store: UserDefaults) -> Bool { store.dictionary(forKey: key)?[path ?? ""] != nil }
    static func set(_ g: Gender, _ path: String?, in store: UserDefaults) {
        var all = store.dictionary(forKey: key) ?? [:]
        all[path ?? ""] = g.rawValue
        store.set(all, forKey: key)
    }

    /// The pet on the desktop now.
    static var current: Gender { of(DesktopApp.settings.string(forKey: "pet"), in: DesktopApp.settings) }
}

/// Two round buttons, ♀ and ♂. Used in the welcome guide and in Settings.
struct GenderToggle: View {
    @Binding var gender: Gender
    var size: CGFloat = 30
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Gender.allCases, id: \.self) { g in
                let on = gender == g
                Button { gender = g } label: {
                    Text(g.symbol).font(.system(size: size * 0.55, weight: .semibold)).foregroundStyle(on ? .white : .primary)
                        .frame(width: size, height: size)
                        .background { if on { Circle().fill(palette.gradient) } else { Circle().fill(.primary.opacity(0.07)) } }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(g.name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
    }
}
