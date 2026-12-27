import Foundation

/// Petting starts with a click and lasts until the cursor leaves her or rests for a while.
struct Petting {
    enum Angle: Int { 
        case front, up, right, downRight, down, downFront, left, upLeft
        case chin, backTop, backMiddle, backLow
        var isExtra: Bool { rawValue >= Angle.chin.rawValue }
    }
    struct Pose: Equatable { var angle: Angle; var onHead: Bool }

    static let rest = 2.5

    private(set) var active = false
    private var last: CGPoint?
    private var moved = 0.0

    mutating func begin(at t: Double) { active = true; moved = t }

    /// `spot` is the cursor over her, 0...1 from bottom left, or nil when it isn't on her.
    mutating func update(_ spot: CGPoint?, at t: Double) {
        guard active, let spot else { self = Petting(); return }
        if let last, spot != last { moved = t }
        last = spot
        if t - moved > Self.rest { self = Petting() }
    }

    /// Head rub up top, cheek scratch lower down, leaning toward the side being stroked.
    /// With the extra art, also under her chin and down her back.
    static func pose(at p: CGPoint, extras: Bool = false) -> Pose {
        if extras, p.x < 0.42, p.y < 0.48 { return Pose(angle: p.y > 0.36 ? .backTop : p.y > 0.24 ? .backMiddle : .backLow, onHead: false) }
        if extras, p.x >= 0.42, (0.38..<0.5).contains(p.y) { return Pose(angle: .chin, onHead: false) }
        let side = p.x < 0.4 ? 0 : p.x > 0.6 ? 2 : 1
        if p.y > 0.7 { return Pose(angle: [.upLeft, .front, .up][side], onHead: true) }
        if p.y > 0.45 { return Pose(angle: [.left, .front, .right][side], onHead: false) }
        return Pose(angle: [.down, .downFront, .downRight][side], onHead: false)
    }
}
