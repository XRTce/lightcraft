nonisolated extension Call {
    /// {settings: {layout, image, page, job}, papers: [{name, width, height}], …}; lengths are inches.
    static let printSettings = Call("print.get")
    static func setPrint(_ change: [String: JSON]) -> Call { Call("print.set", change) }

    static func slideshowPlayback(_ change: [String: JSON] = [:]) -> Call { Call("slideshow.playback", change) }
    /// {templates: [{id, name}]}
    static let slideshowTemplates = Call("slideshow.templates.list")
    static func applySlideshowTemplate(_ id: String) -> Call { Call("slideshow.templates.apply", ["id": JSON(id)]) }
    static func exportSlideshow(_ format: String, to path: String, _ photos: [UInt64]) -> Call {
        Call("slideshow.export", ["format": JSON(format), "path": JSON(path), "ids": JSON(photos)])
    }
    static let slideshowExportStatus = Call("slideshow.exportStatus")
}
