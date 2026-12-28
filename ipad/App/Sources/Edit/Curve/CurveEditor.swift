import LightCraftBridge
import SwiftUI
import UniformTypeIdentifiers

struct CurveSection: View {
    let editor: EditorModel
    let develop: Develop
    let edits: Edits
    private var library: LibraryModel { editor.library }

    var body: some View {
        @Bindable var adjust = editor.adjust
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Picker("Curve", selection: $adjust.curveChannel) {
                    ForEach(CurveChannel.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                AimButton(editor: editor, aim: .curve, title: "Drag on the Photo", symbol: "hand.draw")
                CurveMenu(editor: editor)
            }
            if adjust.curveChannel == .parametric {
                RegionCurve(editor: editor, develop: develop)
                ControlList(editor: editor, develop: develop, section: .curve)
            } else {
                PointCurve(editor: editor, channel: adjust.curveChannel, stored: edits.curve.points(adjust.curveChannel))
                    .id(adjust.curveChannel)
                if let saturation = develop.control("curve.refineSaturation") { ControlSlider(editor: editor, control: saturation) }
            }
        }
    }
}

extension CurveChannel {
    /// Short: five of them share a row.
    var title: LocalizedStringKey {
        switch self {
        case .parametric: "Tones"
        case .master: "RGB"
        case .red: "Red"
        case .green: "Green"
        case .blue: "Blue"
        }
    }

    var color: Color {
        switch self {
        case .parametric, .master: .white
        case .red: Color(red: 1, green: 0.35, blue: 0.32)
        case .green: Color(red: 0.35, green: 0.85, blue: 0.4)
        case .blue: Color(red: 0.4, green: 0.6, blue: 1)
        }
    }
}

nonisolated extension Edits.Curve {
    func points(_ channel: CurveChannel) -> [[Double]] {
        switch channel {
        case .parametric: []
        case .master: master
        case .red: red
        case .green: green
        case .blue: blue
        }
    }
}

/// Saved curves, and resetting.
private struct CurveMenu: View {
    let editor: EditorModel
    @State private var presets: CurvePresets?
    @State private var isNaming = false
    @State private var name = ""
    @State private var isImporting = false
    @State private var deleting: String?
    private var library: LibraryModel { editor.library }

    private nonisolated struct Imported: Decodable, Sendable { let imported: [String]; let failed: [[JSON]] }

    var body: some View {
        Menu {
            Section("Saved Curves") {
                ForEach(presets?.presets ?? []) { preset in
                    Toggle(preset.builtin == true ? translated(preset.name) : preset.name, isOn: Binding { presets?.current == preset.name } set: { _ in
                        library.run(.applyCurvePreset(preset.name))
                    })
                }
            }
            Button("Save Curve…", systemImage: "plus") { name = ""; isNaming = true }
            Button("Import Curves…", systemImage: "square.and.arrow.down") { isImporting = true }
            if let own = presets?.presets.filter({ $0.builtin != true }), !own.isEmpty {
                Menu("Delete Saved Curve", systemImage: "trash") {
                    ForEach(own) { preset in Button(preset.name, role: .destructive) { deleting = preset.name } }
                }
            }
            Button("Reset This Curve", systemImage: "arrow.counterclockwise") { library.run(.resetCurve(editor.adjust.curveChannel)) }
        } label: {
            Image(systemName: "ellipsis").frame(width: Design.row, height: Design.row).contentShape(.rect)
        }
        .accessibilityLabel("Curve Options")
        .task(id: library.edits?.curve) { await load() }
        .alert("Save Curve", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { change(.saveCurvePreset(name)) }.disabled(name.isEmpty)
        }
        .confirmationDialog("Delete “\(deleting ?? "")”?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let deleting { change(.deleteCurvePreset(deleting)) } }
        } message: {
            Text("Photos that use it keep their look.")
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json, .data], allowsMultipleSelection: true) { result in
            Task {
                await library.report {
                    let urls = try result.get()
                    let answer = await withAccess(to: urls) { await library.ask(.importCurvePresets($0), as: Imported.self) }
                    if let failed = answer?.failed, !failed.isEmpty { library.failure = failures(failed) }
                }
                await load()
            }
        }
    }

    private func load() async { presets = await library.ask(.curvePresets) }

    private func change(_ call: Call) {
        Task {
            await library.run(call).value
            await load()
        }
    }
}

/// The square behind a curve: histogram, grid and the curve itself.
private struct CurvePlot {
    var histogram: [Float]
    var channel: CurveChannel
    var curve: [Double]
    var points: [Position] = []
    var selected: Int?

    func draw(in context: GraphicsContext, size: CGSize) {
        drawHistogram(context, size)
        var grid = Path()
        for i in 1..<4 {
            let at = Double(i) / 4
            grid.move(to: CGPoint(x: at * size.width, y: 0))
            grid.addLine(to: CGPoint(x: at * size.width, y: size.height))
            grid.move(to: CGPoint(x: 0, y: at * size.height))
            grid.addLine(to: CGPoint(x: size.width, y: at * size.height))
        }
        context.stroke(grid, with: .color(.white.opacity(0.1)))
        var diagonal = Path()
        diagonal.move(to: CGPoint(x: 0, y: size.height))
        diagonal.addLine(to: CGPoint(x: size.width, y: 0))
        context.stroke(diagonal, with: .color(.white.opacity(0.2)))

        var line = Path()
        let last = Double(max(curve.count - 1, 1))
        line.addLines(curve.enumerated().map { CGPoint(x: Double($0.offset) / last * size.width, y: (1 - $0.element) * size.height) })
        context.stroke(line, with: .color(channel.color), lineWidth: 2)
        for (i, p) in points.enumerated() {
            let radius = i == selected ? 8.0 : 5.5
            let box = CGRect(x: p.x * size.width - radius, y: (1 - p.y) * size.height - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: box), with: .color(channel.color))
            if i == selected { context.stroke(Path(ellipseIn: box.insetBy(dx: -2, dy: -2)), with: .color(.accentColor), lineWidth: 2) }
        }
    }

    private func drawHistogram(_ context: GraphicsContext, _ size: CGSize) {
        guard histogram.count >= 6 else { return }
        let bins = histogram.count / 3
        let channels: [Int] = switch channel {
        case .parametric, .master: [0, 1, 2]
        case .red: [0]
        case .green: [1]
        case .blue: [2]
        }
        var area = Path()
        area.move(to: CGPoint(x: 0, y: size.height))
        for bin in 0..<bins {
            let height = channels.map { Double(histogram[$0 * bins + bin]) }.reduce(0, +) / Double(channels.count)
            area.addLine(to: CGPoint(x: Double(bin) / Double(bins - 1) * size.width, y: (1 - height) * size.height))
        }
        area.addLine(to: CGPoint(x: size.width, y: size.height))
        area.closeSubpath()
        context.fill(area, with: .color(.white.opacity(0.1)))
    }
}

private let samples = 129

/// The curve of the four region sliders. Dragging a region up or down moves its slider.
private struct RegionCurve: View {
    let editor: EditorModel
    let develop: Develop
    @State private var curve: [Double] = []
    @State private var dragged: (control: String, from: Double)?
    private var library: LibraryModel { editor.library }

    var body: some View {
        let plot = CurvePlot(histogram: editor.histogram, channel: .parametric, curve: curve)
        GeometryReader { graph in
            Canvas { context, size in plot.draw(in: context, size: size) }
                .contentShape(.rect)
                .gesture(drag(graph.size))
        }
        .aspectRatio(1, contentMode: .fit)
        .background(.black.opacity(0.35), in: .rect(cornerRadius: 6))
        .task(id: develop.controls(.curve).map(\.value)) {
            await library.report { curve = try await library.engine?.parametricCurve(samples) ?? [] }
        }
        .accessibilityElement()
        .accessibilityLabel("Tone Curve")
        .accessibilityHint("Change it with the sliders below.")
        .accessibilityIdentifier("curve")
    }

    private func region(at x: Double) -> String {
        let split = { (name: String) in develop.control("curve.split\(name)")?.value ?? 0 }
        let x = x * 100
        if x < split("Shadows") { return "curve.shadows" }
        if x < split("Mid") { return "curve.darks" }
        return x < split("Highlights") ? "curve.lights" : "curve.highlights"
    }

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { touch in
                if dragged == nil {
                    let control = region(at: touch.startLocation.x / size.width)
                    dragged = (control, develop.control(control)?.value ?? 0)
                    library.beginDrag()
                }
                guard let dragged else { return }
                let value = dragged.from - touch.translation.height / size.height * 200
                library.set(dragged.control, to: value.rounded().clamped(to: -100...100))
            }
            .onEnded { _ in
                guard dragged != nil else { return }
                dragged = nil
                library.endDrag()
            }
    }
}

/// A curve through points. A tap adds one on the curve, a drag moves the nearest or a new one.
private struct PointCurve: View {
    let editor: EditorModel
    let channel: CurveChannel
    let stored: [[Double]]
    @State private var live: LiveEdit
    /// Ahead of the engine's answer while a finger is down.
    @State private var dragged: CurvePoints?
    @State private var grabbed: (index: Int, from: Position)?
    @State private var selected: Int?
    @State private var isMoving = false
    @FocusState private var isFocused: Bool

    init(editor: EditorModel, channel: CurveChannel, stored: [[Double]]) {
        self.editor = editor
        self.channel = channel
        self.stored = stored
        _live = State(initialValue: LiveEdit(library: editor.library))
    }

    private var points: CurvePoints { dragged ?? CurvePoints(stored) }

    var body: some View {
        let shown = points
        let plot = CurvePlot(
            histogram: editor.histogram, channel: channel, curve: pointCurve(points: shown.points, count: UInt32(samples)), points: shown.points,
            selected: selected)
        VStack(spacing: 6) {
            GeometryReader { graph in
                Canvas { context, size in plot.draw(in: context, size: size) }
                    .contentShape(.rect)
                    .gesture(drag(graph.size))
                    .overlay { handles(shown, graph.size) }
                    .overlay { if isMoving, let selected { magnifier(plot, shown.points[min(selected, shown.points.count - 1)], graph.size) } }
            }
            .aspectRatio(1, contentMode: .fit)
            .background(.black.opacity(0.35), in: .rect(cornerRadius: 6))
            .focusable()
            .focused($isFocused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .delete, .deleteForward], phases: [.down, .repeat], action: press)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Tone Curve")
            .accessibilityIdentifier("curve")
            readout(shown)
        }
    }

    // MARK: Editing

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { touch in
                if grabbed == nil { grab(touch.startLocation, size) }
                guard let grabbed, abs(touch.translation.width) + abs(touch.translation.height) > 3 || isMoving else { return }
                if !isMoving {
                    isMoving = true
                    live.begin()
                }
                var now = points
                now.move(
                    grabbed.index,
                    to: Position(x: grabbed.from.x + touch.translation.width / size.width, y: grabbed.from.y - touch.translation.height / size.height))
                dragged = now
                live.step { .curve(channel, now.points) }
            }
            .onEnded { _ in
                guard grabbed != nil else { return }
                grabbed = nil
                if isMoving {
                    isMoving = false
                    live.end()
                } else if let dragged {
                    live.run(.curve(channel, dragged.points)) // a tap that added a point
                }
                settle()
            }
    }

    private func grab(_ at: CGPoint, _ size: CGSize) {
        isFocused = true
        let place = Position(x: at.x / size.width, y: 1 - at.y / size.height)
        var now = points
        if let near = now.nearest(place, within: Design.row / 2 / size.width) {
            selected = near
            grabbed = (near, now.points[near])
            return
        }
        // (on the curve, so adding a point changes nothing until it is moved)
        let height = pointCurve(points: now.points, count: 1025)[Int((place.x.clamped(to: 0...1) * 1024).rounded())]
        guard let index = now.insert(Position(x: place.x, y: height)) else { return }
        selected = index
        grabbed = (index, now.points[index])
        dragged = now
    }

    /// Keep the drawn points until the engine's have arrived.
    private func settle() {
        live.then {
            Task {
                try? await Task.sleep(for: .milliseconds(200))
                if grabbed == nil { dragged = nil }
            }
        }
    }

    private func edit(_ change: (inout CurvePoints) -> Void) {
        var now = points
        change(&now)
        dragged = now
        live.run(.curve(channel, now.points))
        settle()
    }

    private func nudge(_ index: Int, _ dx: Double, _ dy: Double) {
        edit { $0.move(index, to: Position(x: $0.points[index].x + dx, y: $0.points[index].y + dy)) }
    }

    private func removeSelected() {
        guard let selected, points.canRemove(selected) else { return }
        edit { $0.remove(selected) }
        self.selected = nil
    }

    private func press(_ key: KeyPress) -> KeyPress.Result {
        guard let selected, points.points.indices.contains(selected) else { return .ignored }
        let step = (key.modifiers.contains(.shift) ? 10.0 : 1) / 255
        switch key.key {
        case .leftArrow: nudge(selected, -step, 0)
        case .rightArrow: nudge(selected, step, 0)
        case .upArrow: nudge(selected, 0, step)
        case .downArrow: nudge(selected, 0, -step)
        default: removeSelected()
        }
        return .handled
    }

    // MARK: Around the graph

    /// For VoiceOver: one adjustable element per point.
    private func handles(_ shown: CurvePoints, _ size: CGSize) -> some View {
        ForEach(shown.points.indices, id: \.self) { i in
            let p = shown.points[i]
            Color.clear.frame(width: Design.row, height: Design.row)
                .position(x: p.x * size.width, y: (1 - p.y) * size.height)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel(Text("Point \(i + 1)"))
                .accessibilityValue(Text("Input \(level(p.x)), output \(level(p.y))"))
                .accessibilityAdjustableAction { direction in
                    selected = i
                    nudge(i, 0, direction == .increment ? 4.0 / 255 : -4.0 / 255)
                }
        }
    }

    private func magnifier(_ plot: CurvePlot, _ p: Position, _ size: CGSize) -> some View {
        let width = 110.0, scale = 3.0
        let at = CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height)
        // Beside the finger, on the side with room.
        let x = at.x > size.width / 2 ? at.x - 90 : at.x + 90
        let y = max(at.y - 70, -20)
        return Canvas { context, box in
            var context = context
            context.translateBy(x: box.width / 2 - at.x * scale, y: box.height / 2 - at.y * scale)
            plot.draw(in: context, size: CGSize(width: size.width * scale, height: size.height * scale))
        }
        .frame(width: width, height: width)
        .background(Color(white: 0.08))
        .clipShape(.circle)
        .overlay { Circle().stroke(.white.opacity(0.6)) }
        .shadow(radius: 6)
        .position(x: x, y: y)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func level(_ value: Double) -> Int { Int((value * 255).rounded()) }

    private func readout(_ shown: CurvePoints) -> some View {
        HStack {
            if let selected, shown.points.indices.contains(selected) {
                let p = shown.points[selected]
                Text("Input \(level(p.x)), output \(level(p.y))").monospacedDigit()
                Spacer()
                Button("Delete Point", systemImage: "trash", action: removeSelected)
                    .labelStyle(.iconOnly).frame(width: Design.row, height: Design.row).disabled(!shown.canRemove(selected))
            } else {
                Text("Tap the curve to add a point.")
                Spacer()
            }
        }
        .font(.footnote).foregroundStyle(.secondary).frame(minHeight: Design.row)
    }
}
