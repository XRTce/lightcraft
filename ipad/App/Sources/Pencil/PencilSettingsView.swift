import SwiftUI
import UIKit

/// How the Pencil draws, and what the one in use can do.
struct PencilSettingsView: View {
    /// `nil` outside the editor.
    var pencil: PencilControl?
    @AppStorage(PencilSettings.firmnessKey) private var firmness = 0.0
    @AppStorage(PencilSettings.tiltKey) private var tiltWidens = false
    @AppStorage(PencilSettings.rollKey) private var rollTurns = true
    @State private var onlyPencil = PencilSettings.onlyPencilDraws
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Only Pencil Draws", isOn: $onlyPencil)
                        .onChange(of: onlyPencil) { UserDefaults.standard.set(onlyPencil, forKey: PencilSettings.onlyKey) }
                        .accessibilityIdentifier("pencil-only")
                } footer: {
                    Text("One finger moves the photo while a brush is in use. Off: one finger paints, two move the photo.")
                }
                Section {
                    PressureGraph(curve: PressureCurve(firmness: firmness)).frame(height: 120)
                    Slider(value: $firmness, in: -1...1, step: 0.1) { Text("Pressure") } minimumValueLabel: { Text("Light") } maximumValueLabel: { Text("Firm") }
                        .accessibilityIdentifier("pencil-pressure")
                    Toggle("Tilt Widens the Brush", isOn: $tiltWidens)
                    Toggle("Roll Turns Gradients", isOn: $rollTurns)
                } header: {
                    Text("Pressure, Tilt and Roll")
                } footer: {
                    Text("Move the slider until your hand paints fully without effort.")
                }
                Section {
                    LabeledContent("Double-Tap", value: name(UIPencilInteraction.preferredTapAction))
                    LabeledContent("Squeeze", value: name(UIPencilInteraction.preferredSqueezeAction))
                } header: {
                    Text("Gestures")
                } footer: {
                    Text("These follow Settings › Apple Pencil. Everything they do is also in the tool's panel.")
                }
                if let pencil {
                    Section {
                        ForEach(PencilControl.Skill.allCases, id: \.self) { skill in
                            let isSeen = pencil.skills.contains(skill)
                            // (a label as the value of `LabeledContent` makes the row several times too high)
                            HStack {
                                Text(title(skill))
                                Spacer()
                                Text(isSeen ? "Works" : "Not Seen Yet").foregroundStyle(.secondary)
                                Image(systemName: isSeen ? "checkmark.circle.fill" : "circle.dotted")
                                    .foregroundStyle(isSeen ? Color.green : .secondary).accessibilityHidden(true)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        Text("Your Pencil")
                    } footer: {
                        Text(
                            "Seen since this photo was opened. Pressure needs Apple Pencil 1, 2 or Pro; hover needs Pencil 2, Pro or USB-C and an iPad that supports it; double-tap needs Pencil 2 or Pro; squeeze and roll need Pencil Pro."
                        )
                    }
                }
            }
            .navigationTitle("Apple Pencil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func title(_ skill: PencilControl.Skill) -> LocalizedStringKey {
        switch skill {
        case .pressure: "Pressure"
        case .hover: "Hover"
        case .roll: "Roll"
        case .doubleTap: "Double-Tap"
        case .squeeze: "Squeeze"
        }
    }

    private func name(_ action: UIPencilPreferredAction) -> String {
        switch PencilAction(action) {
        case .toggleEraser: String(localized: "Paint or Erase")
        case .previousTool: String(localized: "Last Tool")
        case .showPalette: String(localized: "Brush Palette")
        case .nothing: action == .ignore ? String(localized: "Off") : String(localized: "Set by the System")
        }
    }
}

private struct PressureGraph: View {
    let curve: PressureCurve

    var body: some View {
        Canvas { context, size in
            var line = Path()
            for step in 0...60 {
                let x = Double(step) / 60, p = CGPoint(x: x * size.width, y: (1 - curve(x)) * (size.height - 4) + 2)
                if step == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            context.stroke(line, with: .color(.accentColor), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}
