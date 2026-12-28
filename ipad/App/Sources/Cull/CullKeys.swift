import SwiftUI

/// Rating, flag and colour label by hardware keyboard, for the selected photos.
struct CullKeys: View {
    @Environment(LibraryModel.self) private var library
    /// Then go to the next photo.
    var advance = false
    /// `nil`: the selection.
    var photo: UInt64?
    /// After a key, for a view that shows what was done.
    var onDone: () -> Void = {}

    var body: some View {
        ZStack {
            Button("Pick") { run(.flag("pick", ids, advance: advance)) }.keyboardShortcut("p", modifiers: [])
            Button("Reject") { run(.flag("reject", ids, advance: advance)) }.keyboardShortcut("x", modifiers: [])
            Button("No Flag") { run(.flag("none", ids, advance: advance)) }.keyboardShortcut("u", modifiers: [])
            ForEach(0...5, id: \.self) { stars in
                Button("\(stars) Stars") { run(.rate(stars, ids, advance: advance)) }
                    .keyboardShortcut(KeyEquivalent(Character("\(stars)")), modifiers: [])
            }
            // (purple has no key on the desktop either)
            ForEach(Array(["red", "yellow", "green", "blue"].enumerated()), id: \.offset) { index, label in
                Button(PhotoActions.title(ofLabel: label)) { run(.label(label, ids, advance: advance)) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 6)")), modifiers: [])
            }
            Button("Next Flag") { run(.cycleFlag(ids, advance: advance)) }.keyboardShortcut("`", modifiers: [])
            Button("Flag Up") { run(.stepFlag(up: true, ids, advance: advance)) }.keyboardShortcut(.upArrow)
            Button("Flag Down") { run(.stepFlag(up: false, ids, advance: advance)) }.keyboardShortcut(.downArrow)
            Button("One Star More") { run(.stepRating(up: true, ids, advance: advance)) }.keyboardShortcut("]", modifiers: [])
            Button("One Star Less") { run(.stepRating(up: false, ids, advance: advance)) }.keyboardShortcut("[", modifiers: [])
            Button("Add to Target Album") { library.toggleTarget(ids) }.keyboardShortcut("b", modifiers: [])
        }
        .invisibleKeys()
    }

    private var ids: [UInt64]? { photo.map { [$0] } }

    private func run(_ call: Call) {
        library.run(call)
        onDone()
    }
}

/// Flag, stars and colour label by touch, for one photo.
struct CullBar: View {
    @Environment(LibraryModel.self) private var library
    let photo: GridPhotoMarks
    var advance = false
    /// Narrow windows get smaller gaps, never smaller targets.
    var isCompact = false
    var onDone: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            flag("reject", "Reject", on: "flag.slash.fill", off: "flag.slash")
            flag("pick", "Pick", on: "flag.fill", off: "flag")
            Divider().frame(height: 24).padding(.horizontal, 6)
            stars
            Divider().frame(height: 24).padding(.horizontal, 6)
            label
        }
        .foregroundStyle(.white)
    }

    private func run(_ call: Call) {
        library.run(call)
        onDone()
    }

    /// Named by its photo only where that is not the selection, whose engine command can also step on.
    private var ids: [UInt64]? { advance ? nil : [photo.id] }

    private func flag(_ id: String, _ title: LocalizedStringKey, on: String, off: String) -> some View {
        let isOn = photo.flag == id
        return Button { run(.flag(isOn ? "none" : id, ids, advance: advance && !isOn)) } label: {
            Image(systemName: isOn ? on : off).frame(width: Design.row, height: Design.row).contentShape(.rect)
        }
        .foregroundStyle(isOn && id == "reject" ? Color.red : .white)
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("cull-\(id)")
    }

    private var stars: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { star in
                // The star that is set already takes the rating away.
                Button { run(.rate(photo.rating == star ? 0 : star, ids, advance: advance && photo.rating != star)) } label: {
                    Image(systemName: star <= photo.rating ? "star.fill" : "star")
                        .foregroundStyle(star <= photo.rating ? Color.white : .secondary)
                        .frame(width: isCompact ? 34 : Design.row, height: Design.row)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue("\(photo.rating) stars")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1 : direction == .decrement ? -1 : 0
            let rating = (photo.rating + step).clamped(to: 0...5)
            if rating != photo.rating { library.run(.rate(rating, [photo.id])) }
        }
        .accessibilityIdentifier("cull-rating")
    }

    private var label: some View {
        Menu {
            ForEach(PhotoActions.labels + ["none"], id: \.self) { name in
                Button(PhotoActions.title(ofLabel: name), systemImage: (photo.label ?? "none") == name ? "checkmark" : "circle.fill") {
                    run(.label(name, ids, advance: advance && name != "none"))
                }
                .tint(name == "none" ? nil : Color(uiColor: .label(name)))
            }
        } label: {
            Image(systemName: photo.label == nil ? "circle" : "circle.fill")
                .foregroundStyle(photo.label.map { Color(uiColor: .label($0)) } ?? .white)
                .frame(width: Design.row, height: Design.row)
                .contentShape(.rect)
        }
        .accessibilityLabel("Color Label")
        .accessibilityValue(PhotoActions.title(ofLabel: photo.label ?? "none"))
        .accessibilityIdentifier("cull-label")
    }
}
