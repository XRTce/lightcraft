/// An engine command (docs/control-protocol.md): its stored properties are the JSON parameters. Add one here per
/// command the app uses; views never spell out command ids or JSON.
nonisolated protocol EngineCommand: Encodable, Sendable {
    var id: String { get }
}

nonisolated extension EngineCommand where Self: RawRepresentable<String> {
    var id: String { rawValue }
    func encode(to encoder: any Encoder) throws { _ = encoder.container(keyedBy: NoParameters.self) }
}

private nonisolated enum NoParameters: CodingKey {}

/// Commands without parameters.
nonisolated enum Command: String, EngineCommand {
    case undo = "edit.undo"
    case redo = "edit.redo"
    /// Between these two, slider changes make one undo step.
    case beginInteraction = "develop.beginInteraction"
    case endInteraction = "develop.endInteraction"
}

nonisolated struct Select: EngineCommand {
    var id: String { "library.select" }
    let ids: [UInt64]
}
