nonisolated extension Call {
    /// {settings: {layout, image, page, job}, papers: [{name, width, height}], …}; lengths are inches.
    static let printSettings = Call("print.get")
    static func setPrint(_ change: [String: JSON]) -> Call { Call("print.set", change) }

    static func slideshowPlayback(_ change: [String: JSON] = [:]) -> Call { Call("slideshow.playback", change) }
    /// {templates: [{id, name}]}
    static let slideshowTemplates = Call("slideshow.templates.list")
    /// `area`: layout, overlays or titles. Without a change it reads them.
    static func slideshowStyle(_ area: String, _ change: [String: JSON] = [:]) -> Call {
        switch area {
        case "layout": Call("slideshow.layout", change)
        case "overlays": Call("slideshow.overlays", change)
        default: Call("slideshow.titles", change)
        }
    }
    static func saveSlideshowTemplate(_ name: String) -> Call { Call("slideshow.templates.save", ["name": JSON(name)]) }
    static func updateSlideshowTemplate(_ id: String) -> Call { Call("slideshow.templates.update", ["id": JSON(id)]) }
    static func renameSlideshowTemplate(_ id: String, _ name: String) -> Call { Call("slideshow.templates.rename", ["id": JSON(id), "name": JSON(name)]) }
    static func deleteSlideshowTemplate(_ id: String) -> Call { Call("slideshow.templates.delete", ["id": JSON(id)]) }
    static func importSlideshowTemplate(_ path: String) -> Call { Call("slideshow.templates.import", ["path": JSON(path)]) }
    static func exportSlideshowTemplate(_ id: String, to path: String) -> Call { Call("slideshow.templates.export", ["id": JSON(id), "path": JSON(path)]) }
    static func applySlideshowTemplate(_ id: String) -> Call { Call("slideshow.templates.apply", ["id": JSON(id)]) }
    static func exportSlideshow(_ format: String, to path: String, _ photos: [UInt64]) -> Call {
        Call("slideshow.export", ["format": JSON(format), "path": JSON(path), "ids": JSON(photos)])
    }
    static let slideshowExportStatus = Call("slideshow.exportStatus")
}
