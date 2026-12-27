import Foundation

/// Petting starts with a click and lasts until the cursor leaves her or rests for a while.
struct Petting {
    enum Angle: Int { case front, up, right, downRight, down, downFront, left, upLeft }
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
    static func pose(at p: CGPoint) -> Pose {
        let side = p.x < 0.4 ? 0 : p.x > 0.6 ? 2 : 1
        if p.y > 0.7 { return Pose(angle: [.upLeft, .front, .up][side], onHead: true) }
        if p.y > 0.45 { return Pose(angle: [.left, .front, .right][side], onHead: false) }
        return Pose(angle: [.down, .downFront, .downRight][side], onHead: false)
    }
}
