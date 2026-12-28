import Foundation

/// What a double-tap or a squeeze of the Pencil does here.
nonisolated enum PencilAction: Equatable, Sendable { case nothing, toggleEraser, previousTool, showPalette }

/// How hard one must press for how much paint.
nonisolated struct PressureCurve: Equatable, Sendable {
    /// -1 (a light hand paints fully) to 1 (only a firm hand does); 0: as the Pencil reports it.
    var firmness = 0.0

    func callAsFunction(_ pressure: Double) -> Double {
        guard pressure.isFinite else { return 1 }
        // The Pencil reports about a third for ordinary writing; the engine wants 1 for a full brush.
        let p = min(1, max(0, pressure) * 2)
        return pow(p, pow(3, firmness))
    }
}

nonisolated enum PencilTilt {
    /// How much wider a brush is when the Pencil lies `altitude` radians above the glass: not above 50°, double below 20°.
    static func widening(altitude: Double) -> Double {
        let upright = 50 * Double.pi / 180, flat = 20 * Double.pi / 180
        return 1 + ((upright - altitude) / (upright - flat)).clamped(to: 0...1)
    }
}

/// How far the barrel was rolled since the stroke began, in degrees, past the point where the Pencil's angle starts over.
nonisolated struct PencilRoll: Sendable {
    private var last: Double
    private(set) var degrees = 0.0

    init(_ radians: Double) { last = radians }

    mutating func moved(to radians: Double) {
        degrees += remainder(radians - last, 2 * .pi) * 180 / .pi
        last = radians
    }
}

/// Values people set once for all windows.
nonisolated enum PencilSettings {
    static let firmnessKey = "pencil.firmness", tiltKey = "pencil.tiltWidens", rollKey = "pencil.rollTurns", onlyKey = "pencil.onlyDraws"
    private static var store: UserDefaults { .standard }

    static var curve: PressureCurve { PressureCurve(firmness: store.double(forKey: firmnessKey)) }
    static var tiltWidens: Bool { store.bool(forKey: tiltKey) }
    static var rollTurns: Bool { store.object(forKey: rollKey) as? Bool ?? true }
}
