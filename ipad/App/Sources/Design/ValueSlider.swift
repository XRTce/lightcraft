import SwiftUI

/// The app's slider. Drag anywhere on the row: it moves by how far the finger goes, never jumps to it, and moves finer the
/// further the finger is above or below. Double-tap resets; a tap on the number types one; arrow keys and VoiceOver step.
struct ValueSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    var neutral = 0.0
    /// The track is filled from its start, not from ``neutral``: for amounts that have no middle.
    var fillsFromStart = false
    var step = 1.0
    var decimals = 0
    var track = AnyShapeStyle(Color.white.opacity(0.18))
    /// Between a value and its place on the track, 0 to 1, where that is not linear.
    var position: ((Double) -> Double)?
    var valueAt: ((Double) -> Double)?
    let onChange: (Double) -> Void
    /// `true` when a drag begins, `false` when it ends.
    var onDrag: (Bool) -> Void = { _ in }
    var onReset: (() -> Void)?

    /// While the drag goes on, ahead of the engine's answer.
    @State private var dragged: Double?
    @State private var place = 0.0
    @State private var last: CGFloat?
    @State private var typing = false
    @State private var typed = ""
    @FocusState private var focused: Bool

    private var shown: Double { dragged ?? value }
    private func place(of v: Double) -> Double {
        position?(v) ?? (v - range.lowerBound) / max(range.upperBound - range.lowerBound, .ulpOfOne)
    }
    private func value(at p: Double) -> Double {
        let raw = valueAt?(p) ?? range.lowerBound + p * (range.upperBound - range.lowerBound)
        return ((raw / step).rounded() * step).clamped(to: range)
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).foregroundStyle(shown == neutral ? .secondary : .primary)
                Spacer()
                Button(shown.formatted(.number.precision(.fractionLength(decimals)))) {
                    typed = shown.formatted(.number.precision(.fractionLength(decimals)).grouping(.never))
                    typing = true
                }
                .buttonStyle(.plain).monospacedDigit()
                .popover(isPresented: $typing) {
                    TextField(title, text: $typed).keyboardType(.numbersAndPunctuation).textFieldStyle(.roundedBorder).frame(width: 140).padding()
                        .onSubmit {
                            if let number = try? Double(typed, format: .number) { onChange(number.clamped(to: range)) }
                            typing = false
                        }
                }
            }
            .font(.subheadline)
            GeometryReader { size in
                let width = max(size.size.width - 20, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(track).frame(height: 4).padding(.horizontal, 10)
                    let from = fillsFromStart ? 0 : place(of: neutral.clamped(to: range)) * width, to = place(of: shown) * width
                    Capsule().fill(.white.opacity(0.75)).frame(width: abs(to - from), height: 4).offset(x: min(from, to) + 10)
                    Circle().fill(.white).frame(width: 20, height: 20).shadow(radius: 1).scaleEffect(dragged == nil ? 1 : 1.25).offset(x: to)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(drag(width: width))
                .simultaneousGesture(TapGesture(count: 2).onEnded { onReset?() ?? onChange(neutral) })
            }
            .frame(height: 24)
        }
        .frame(minHeight: Design.row)
        .focusable()
        .focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { key in
            nudge((key.key == .rightArrow ? 1 : -1) * (key.modifiers.contains(.shift) ? 10 : 1))
            return .handled
        }
        .sensoryFeedback(.alignment, trigger: dragged == neutral) { $1 }
        .accessibilityRepresentation {
            Slider(value: Binding { shown } set: { onChange($0) }, in: range, step: step) { Text(title) }
        }
        .accessibilityIdentifier("slider-\(title)")
    }

    private func nudge(_ steps: Double) { onChange((value + steps * step).clamped(to: range)) }

    private func drag(width: Double) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { drag in
                // A mostly vertical start scrolls the panel.
                if dragged == nil {
                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    place = place(of: value)
                    last = drag.location.x
                    onDrag(true)
                }
                let fine = 1 / (1 + max(0, abs(drag.translation.height) - 40) / 40)
                place = (place + (drag.location.x - (last ?? drag.location.x)) / width * fine).clamped(to: 0...1)
                last = drag.location.x
                let new = value(at: place)
                if new != dragged {
                    dragged = new
                    onChange(new)
                }
            }
            .onEnded { _ in
                guard dragged != nil else { return }
                onDrag(false)
                last = nil
                // (keeps the thumb still until the engine's value arrives)
                Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    if last == nil { dragged = nil }
                }
            }
    }
}
