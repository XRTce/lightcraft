import LightCraftBridge

/// The kinds of selection a mask is made of.
nonisolated enum MaskKind: String, CaseIterable, Identifiable, Sendable {
    case brush, linear, radial, subject, background, sky, object, colorRange, luminanceRange
    var id: String { rawValue }
}

/// How a component changes the mask so far.
nonisolated enum MaskOp: String, CaseIterable, Identifiable, Sendable {
    case add, subtract, intersect
    var id: String { rawValue }
}

nonisolated extension Call {
    /// A new mask, or with `op` a new component of the selected one.
    static func addMask(_ kind: MaskKind, op: MaskOp?, _ shape: [String: JSON] = [:]) -> Call {
        var p = shape.filter { $0.key != "kind" && $0.key != "center" && $0.key != "start" && $0.key != "end" }
        // (points go in as lists here and as objects in `mask.update`)
        for key in ["center", "start", "end"] { if let q = shape[key] { p[key] = .array([q["x"], q["y"]]) } }
        p["kind"] = JSON(kind.rawValue)
        guard let op else { return Call("mask.add", p) }
        p["op"] = JSON(op.rawValue)
        return Call("mask.addComponent", p)
    }
    static func addMask(_ gradient: Gradient, op: MaskOp?) -> Call {
        guard case .object(let shape) = gradient.json else { return Call("mask.add") }
        return addMask(shape["kind"] == "radial" ? .radial : .linear, op: op, shape)
    }
    /// `mask`: the selected one if `nil`.
    static func updateMask(_ mask: Int?, component: Int, shape: JSON) -> Call {
        var p: [String: JSON] = ["component": JSON(component), "shape": shape]
        if let mask { p["id"] = JSON(mask) }
        return Call("mask.update", p)
    }
    static func adjustMask(_ mask: Int, _ values: [String: JSON]) -> Call { Call("mask.adjust", ["id": JSON(mask), "values": .object(values)]) }
    static func refineMask(_ mask: Int, _ value: Double) -> Call { Call("mask.refine", ["id": JSON(mask), "value": JSON(value)]) }
    static func maskSection(_ mask: Int, _ section: String, on: Bool) -> Call {
        Call("mask.sectionEnabled", ["id": JSON(mask), "section": JSON(section), "enabled": JSON(on)])
    }

    static func selectMask(_ mask: Int?) -> Call { Call("mask.select", ["id": mask.map { JSON($0) } ?? .null]) }
    static func renameMask(_ mask: Int, _ name: String) -> Call { Call("mask.rename", ["id": JSON(mask), "name": JSON(name)]) }
    static func invertMask(_ mask: Int) -> Call { Call("mask.invert", ["id": JSON(mask)]) }
    static func showMask(_ mask: Int, _ on: Bool) -> Call { Call("mask.visible", ["id": JSON(mask), "visible": JSON(on)]) }
    static func duplicateMask(_ mask: Int, inverted: Bool = false) -> Call { Call("mask.duplicate", ["id": JSON(mask), "invert": JSON(inverted)]) }
    static func moveMask(_ mask: Int, by delta: Int) -> Call { Call("mask.move", ["id": JSON(mask), "delta": JSON(delta)]) }
    static func deleteMask(_ mask: Int) -> Call { Call("mask.delete", ["id": JSON(mask)]) }
    static let deleteAllMasks = Call("mask.deleteAll")

    /// `action`: `invert`, `duplicate`, `delete`, `rename` (with `name`) or `op` (with `op`).
    static func maskComponent(_ mask: Int?, _ component: Int, _ action: String, _ more: [String: JSON] = [:]) -> Call {
        var p = more
        p["component"] = JSON(component)
        p["action"] = JSON(action)
        if let mask { p["id"] = JSON(mask) }
        return Call("mask.component", p)
    }

    /// The colour at a point of the photo, or the colours of the area to `corner`.
    static func sampleMaskColor(_ mask: Int, component: Int, at p: Position, to corner: Position?, add: Bool) -> Call {
        var q: [String: JSON] = ["id": JSON(mask), "component": JSON(component), "x": JSON(p.x), "y": JSON(p.y), "add": JSON(add)]
        if let corner { (q["x2"], q["y2"]) = (JSON(corner.x), JSON(corner.y)) }
        return Call("mask.sampleColor", q)
    }

    static func pickMaskPointColor(_ mask: Int, at p: Position) -> Call {
        Call("mask.pointColor.pick", ["id": JSON(mask), "x": JSON(p.x), "y": JSON(p.y)])
    }
    static func setMaskPointColor(_ mask: Int, _ index: Int, _ field: String, _ value: Double) -> Call {
        Call("mask.pointColor.set", ["id": JSON(mask), "index": JSON(index), field: JSON(value)])
    }
    static func deleteMaskPointColor(_ mask: Int, _ index: Int) -> Call {
        Call("mask.pointColor.delete", ["id": JSON(mask), "index": JSON(index)])
    }

    static let maskEffects = Call("mask.effects")
    static func applyMaskEffect(_ name: String, _ mask: Int) -> Call { Call("mask.applyEffect", ["name": JSON(name), "id": JSON(mask)]) }
    static func saveMaskEffect(_ name: String, _ mask: Int) -> Call {
        Call("mask.saveEffect", ["name": JSON(name), "id": JSON(mask), "fields": "changed"])
    }
    static func deleteMaskEffect(_ name: String) -> Call { Call("mask.deleteEffect", ["name": JSON(name)]) }
}

/// `mask.effects`, as far as the menu shows it.
nonisolated struct MaskEffects: Decodable, Sendable {
    nonisolated struct Group: Decodable, Identifiable, Sendable {
        let name: String
        let effects: [String]
        var id: String { name }
    }
    let groups: [Group]
    let current: String?
}
