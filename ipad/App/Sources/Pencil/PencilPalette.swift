import SwiftUI

/// The small palette at the Pencil's tip. A squeeze opens it, a stroke, a second squeeze or the cross closes it.
struct PencilPalette<Extras: View>: View {
    let at: CGPoint
    @Binding var brush: Brush
    /// `nil`: this brush cannot erase.
    var erases: Binding<Bool>?
    let close: () -> Void
    @ViewBuilder let extras: () -> Extras

    var body: some View {
        GeometryReader { space in
            let width = 280.0, height = 236.0
            VStack(spacing: 4) {
                HStack {
                    if let erases {
                        Picker("Brush", selection: erases) {
                            Text("Paint").tag(false)
                            Text("Erase").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    Spacer(minLength: 8)
                    Button("Close", systemImage: "xmark", action: close).labelStyle(.iconOnly).frame(width: Design.row, height: Design.row)
                }
                SizeSlider(size: $brush.size)
                if erases != nil {
                    ValueSlider(title: String(localized: "Flow"), value: brush.flow, range: 0...100, neutral: 100, onChange: { brush.flow = $0 })
                } else {
                    ValueSlider(title: String(localized: "Feather"), value: brush.feather, range: 0...100, neutral: 50, onChange: { brush.feather = $0 })
                }
                extras().frame(minHeight: Design.row)
            }
            .padding(12)
            .frame(width: width)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
            // Beside the tip, not under the hand, and always whole.
            .position(
                x: (at.x - width / 2 - 24).clamped(to: width / 2 + 8...max(space.size.width - width / 2 - 8, width / 2 + 8)),
                y: at.y.clamped(to: height / 2 + 8...max(space.size.height - height / 2 - 8, height / 2 + 8)))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pencil-palette")
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
}
