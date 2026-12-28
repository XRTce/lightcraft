import SwiftUI
import UIKit

/// Photos over the whole screen, one after the other, as the engine composes slides.
struct SlideshowView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var order: SlideOrder
    @State private var playback = SlideshowPlayback()
    @State private var isPlaying = true
    @State private var showsControls = true
    @State private var showsSettings = false
    @State private var slide: Slide?
    /// Made ahead of time.
    @State private var next: Slide?
    @State private var problem: String?
    @State private var size = CGSize.zero
    /// Another template: all slides look different.
    @State private var look = 0
    @FocusState private var focused: Bool

    private struct Slide: Equatable { let photo: UInt64; let look: Int; let size: CGSize; let image: CGImage }
    private struct Shown: Equatable { let photo: UInt64?; let look: Int; let size: CGSize }
    private struct Clock: Equatable { let shown: UInt64?; let runs: Bool; let seconds: Double }

    init(photos: [UInt64]) { _order = State(initialValue: SlideOrder(photos)) }

    var body: some View {
        ZStack {
            Color.black
            if let slide {
                Image(decorative: slide.image, scale: 1).resizable().scaledToFit().id(slide.photo).transition(.opacity)
                    .accessibilityElement()
                    .accessibilityLabel(library.photos.first { $0.id == slide.photo }?.name ?? "")
                    .accessibilityIdentifier("slide")
            } else if problem == nil {
                ProgressView().tint(.white)
            }
            if let problem { ContentUnavailableView("This Slide Can't Be Shown", systemImage: "exclamationmark.triangle", description: Text(problem)) }
        }
        .ignoresSafeArea()
        .contentShape(.rect)
        .onTapGesture { withAnimation { showsControls.toggle() } }
        .gesture(DragGesture(minimumDistance: 40).onEnded { step($0.translation.width < 0 ? 1 : -1) })
        .overlay(alignment: .bottom) { if showsControls { controls.padding(.bottom, 32) } }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!showsControls)
        .persistentSystemOverlays(.hidden)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.space) { isPlaying.toggle(); return .handled }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onKeyPress(.escape) { dismiss(); return .handled }
        .task {
            focused = true
            playback = await library.ask(.slideshowPlayback()) ?? playback
            if playback.randomOrder { order.shuffle(true) }
        }
        .task(id: Shown(photo: order.current, look: look, size: size)) { await show() }
        .task(id: Clock(shown: slide?.photo, runs: isPlaying && !playback.manual && !showsSettings, seconds: playback.slideDuration)) { await wait() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = BackgroundWork.running > 0 }
    }

    // MARK: Playing

    private func step(_ steps: Int) {
        // (from hand, a show that does not repeat stays at its last slide)
        _ = order.move(steps, repeats: playback.repeat)
    }

    private func wait() async {
        guard slide != nil, isPlaying, !playback.manual, !showsSettings else { return }
        try? await Task.sleep(for: .seconds(playback.slideDuration))
        guard !Task.isCancelled else { return }
        if !order.move(1, repeats: playback.repeat) { withAnimation { (isPlaying, showsControls) = (false, true) } }
    }

    private func show() async {
        guard let photo = order.current, size.width > 0 else { return }
        do {
            let new = if let next, next.photo == photo, next.look == look, next.size == size { next } else { try await make(photo) }
            guard !Task.isCancelled else { return }
            problem = nil
            withAnimation(slide == nil || reduceMotion ? nil : .easeInOut(duration: playback.fadeDuration)) { slide = new }
        } catch {
            guard !Task.isCancelled else { return }
            // (one that fails does not end the show)
            (slide, problem) = (nil, text(of: error))
            if isPlaying, order.photos.count > 1 {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { step(1) }
            }
            return
        }
        if let following = order.photo(1, repeats: playback.repeat), following != photo, let made = try? await make(following), !Task.isCancelled { next = made }
    }

    private func make(_ photo: UInt64) async throws -> Slide {
        guard let engine = library.engine else { throw CancellationError() }
        let (size, look) = (size, look)
        let image = try await engine.slide(photo, width: Int(size.width * scale), height: Int(size.height * scale))
        return Slide(photo: photo, look: look, size: size, image: image)
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 8) {
            button("Close", "xmark") { dismiss() }.accessibilityIdentifier("slideshow-close")
            button("Previous", "backward.fill") { step(-1) }
            button(isPlaying ? "Pause" : "Play", isPlaying ? "pause.fill" : "play.fill") { isPlaying.toggle() }
            button("Next", "forward.fill") { step(1) }
            button("Settings", "slider.horizontal.3") { showsSettings = true }
                .popover(isPresented: $showsSettings) {
                    SlideshowSettings(playback: $playback, photos: order.photos) { look += 1 }.frame(minWidth: 360, minHeight: 460)
                }
        }
        .padding(8)
        .glassEffect(in: .capsule)
        .onChange(of: playback.randomOrder) { order.shuffle(playback.randomOrder) }
    }

    private func button(_ title: LocalizedStringKey, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).frame(width: Design.row, height: Design.row).hoverEffect()
    }
}

private struct SlideshowSettings: View {
    @Binding var playback: SlideshowPlayback
    let photos: [UInt64]
    let restyled: () -> Void
    @Environment(LibraryModel.self) private var library
    @State private var templates: [Template] = []
    @State private var shared: ExportModel.Shared?
    @State private var isExporting = false

    private nonisolated struct Templates: Decodable { let templates: [Template] }
    private nonisolated struct Template: Decodable, Identifiable { let id: String; let name: String }

    var body: some View {
        Form {
            Section("Playback") {
                Toggle("Advance by Hand", isOn: setting(\.manual, "manual"))
                if !playback.manual { NumberSlider(title: "Seconds per Slide", value: setting(\.slideDuration, "slideDuration"), range: 1...30) }
                NumberSlider(title: "Fade (Seconds)", value: setting(\.fadeDuration, "fadeDuration"), range: 0...5)
                Toggle("Shuffle", isOn: setting(\.randomOrder, "randomOrder"))
                Toggle("Repeat", isOn: setting(\.repeat, "repeat"))
            }
            Section("Style") {
                ForEach(templates) { template in
                    Button(template.name) {
                        Task {
                            await library.run(.applySlideshowTemplate(template.id)).value
                            // (a template brings its own times)
                            playback = await library.ask(.slideshowPlayback()) ?? playback
                            restyled()
                        }
                    }
                }
            }
            Section {
                if isExporting {
                    let task = library.tasks.first { $0.label == "Exporting slideshow" }
                    ProgressView(value: Double(task?.done ?? 0), total: Double(max(task?.total ?? 1, 1))) { Text("Exporting…") }
                } else {
                    Button("Share as PDF") { export("pdf", "Slideshow.pdf") }
                    Button("Share as Video") { export("video", "Slideshow.mp4") }
                }
            } footer: {
                Text("Videos are AV1. iPads with an M3, M4 or A17 Pro chip and later play them; older ones may not.")
            }
        }
        .formStyle(.grouped)
        .task { templates = await library.ask(.slideshowTemplates, as: Templates.self)?.templates ?? [] }
        .sheet(item: $shared) { shared in ShareSheet(files: shared.files).onDisappear { Staging.remove(shared.folder) } }
    }

    private func setting<T: JSONValue>(_ path: WritableKeyPath<SlideshowPlayback, T>, _ key: String) -> Binding<T> {
        Binding { playback[keyPath: path] } set: { new in
            playback[keyPath: path] = new
            library.run(.slideshowPlayback([key: new.json]))
        }
    }

    private func export(_ format: String, _ name: String) {
        isExporting = true
        Task {
            await library.report {
                guard let engine = library.engine else { return }
                let folder = try Staging.make()
                let file = folder.appending(path: name)
                try await engine.run(.exportSlideshow(format, to: file.path(percentEncoded: false), photos))
                var status: JSON
                repeat {
                    try await Task.sleep(for: .milliseconds(500))
                    status = try await engine.ask(.slideshowExportStatus)
                } while status["running"].bool == true
                if let why = status["error"].string { throw Problem(why) }
                guard status["cancelled"].bool != true else { return Staging.remove(folder) }
                shared = .init(files: [file], folder: folder)
                let skipped = status["result"]["skipped"].double ?? 0
                if skipped > 0 { library.failure = String(localized: "\(Int(skipped)) photos could not be shown and are missing.") }
            }
            isExporting = false
        }
    }
}

private protocol JSONValue { var json: JSON { get } }
extension Bool: JSONValue { fileprivate var json: JSON { JSON(self) } }
extension Double: JSONValue { fileprivate var json: JSON { JSON(self) } }
