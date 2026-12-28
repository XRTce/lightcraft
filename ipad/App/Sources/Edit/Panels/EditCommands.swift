import Foundation
import LightCraftBridge

/// `labels` oldest first; the photo is as it was after `cursor`.
nonisolated struct PhotoHistory: Decodable, Equatable, Sendable {
    nonisolated struct Version: Decodable, Equatable, Sendable { let name: String; let created: String }
    let history: [String]
    let cursor: Int?
    let versions: [Version]
}

nonisolated extension Call {
    /// Settings by the engine's names, for what has no command of its own. `label`: in the history.
    static func merge(_ settings: [String: JSON], label: String) -> Call {
        Call("develop.merge", ["settings": .object(settings), "label": JSON(label)])
    }

    static func resetSection(_ name: String) -> Call { Call("develop.resetSection", ["section": JSON(name)]) }
    static func section(_ name: String, on: Bool) -> Call { Call("develop.sectionEnabled", ["section": JSON(name), "enabled": JSON(on)]) }
    static let autoFix = Call("develop.autoFix")

    static func hdr(_ on: Bool) -> Call { Call("develop.hdr", ["enabled": JSON(on)]) }
    static func infrared(_ on: Bool) -> Call { Call("develop.infrared", ["enabled": JSON(on)]) }
    static func profile(_ id: String) -> Call { Call("develop.profile", ["id": JSON(id)]) }
    static func blackAndWhite(_ on: Bool) -> Call { Call("develop.treatment", ["bw": JSON(on)]) }
    static let autoBlackAndWhite = Call("develop.autoBwMix")

    /// `asShot`, `auto`, `daylight`…
    static func whiteBalance(_ mode: String) -> Call { Call("develop.wb", ["mode": JSON(mode)]) }
    static func pickWhiteBalance(_ p: Position) -> Call { Call("develop.wbPick", at(p)) }
    /// `{rgb: [percent]}` of the spot, as the photo is now.
    static func sampleWhiteBalance(_ p: Position) -> Call { Call("develop.wbSample", at(p)) }

    /// `off`, `auto`, `level`, `vertical` or `full`.
    static func upright(_ mode: String) -> Call { Call("geometry.upright", ["mode": JSON(mode)]) }
    static func constrainsCrop(_ on: Bool) -> Call { Call("geometry.constrainCrop", ["enabled": JSON(on)]) }

    static func pickMixerNeutral(_ p: Position) -> Call { Call("develop.mixerNeutralPick", at(p)) }
    static let swapRedAndBlue = Call("develop.mixerSwapRB")

    static func negative(_ parameters: [String: JSON]) -> Call { Call("develop.negative", parameters) }
    /// `base` or `gray`.
    static func pickFilm(_ target: String, _ p: Position) -> Call { Call("develop.negativePick", at(p, ["target": JSON(target)])) }

    /// Change the tone or colours under a spot by `delta`; the answer names the sliders it moved.
    static func adjustCurve(at p: Position, _ channel: CurveChannel, by delta: Double) -> Call {
        Call("develop.targeted", at(p, ["target": "curve", "channel": JSON(channel.rawValue), "delta": JSON(delta)]))
    }
    static func adjustMixer(at p: Position, _ property: MixerProperty, by delta: Double) -> Call {
        Call("develop.targeted", at(p, ["target": JSON(property.rawValue), "delta": JSON(delta)]))
    }

    static func at(_ p: Position, _ more: [String: JSON] = [:]) -> [String: JSON] {
        more.merging(["x": JSON(p.x), "y": JSON(p.y)]) { $1 }
    }

    // MARK: Versions, history, compare

    static let photoHistory = Call("history.list")
    static func goTo(step: Int) -> Call { Call("history.restore", ["index": JSON(step)]) }
    static let clearHistory = Call("history.clear")
    static func createVersion(_ name: String) -> Call { Call("version.create", ["name": JSON(name)]) }
    static func restoreVersion(_ index: Int) -> Call { Call("version.restore", ["index": JSON(index)]) }
    static func updateVersion(_ index: Int) -> Call { Call("version.update", ["index": JSON(index)]) }
    static func renameVersion(_ index: Int, _ name: String) -> Call { Call("version.rename", ["index": JSON(index), "name": JSON(name)]) }
    static func deleteVersion(_ index: Int) -> Call { Call("version.delete", ["index": JSON(index)]) }

    /// What Before shows, until the app closes.
    static let beforeIsImport = Call("beforeAfter.setBefore", ["source": "import"])
    static let beforeIsNow = Call("beforeAfter.setBefore", ["source": "current"])
    static func beforeIsVersion(_ name: String) -> Call { Call("beforeAfter.setBefore", ["source": "version", "name": JSON(name)]) }
}
