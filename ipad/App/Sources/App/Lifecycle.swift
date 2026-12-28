import LightCraftBridge
import SwiftUI
import UIKit

extension LibraryModel {
    /// iPadOS may end the app at any moment once it is in the background, so everything is saved right then.
    func enterBackground() async {
        guard let engine else { return }
        pace = .pause
        ahead.stop()
        engine.pauseThumbnails(true)
        let time = UIApplication.shared.beginBackgroundTask(withName: "Save library")
        await report { try await engine.saveAll() }
        if time != .invalid { UIApplication.shared.endBackgroundTask(time) }
    }

    func becomeActive() {
        engine?.pauseThumbnails(false)
        pace = .normal
    }
}

private struct LifecycleModifier: ViewModifier {
    let model: LibraryModel
    /// Read in the `App`, where it is the state of all windows together.
    let phase: ScenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: phase) { _, phase in
                switch phase {
                case .background: Task { await model.enterBackground() }
                case .active: model.becomeActive()
                default: break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                Task { await model.report { try await model.engine?.freeMemory() } }
            }
    }
}

extension View {
    func followsLifecycle(of model: LibraryModel, phase: ScenePhase) -> some View {
        modifier(LifecycleModifier(model: model, phase: phase))
    }
}

/// Shown instead of the grid when the library does not open: an empty grid would look like lost photos.
struct LibraryUnavailableView: View {
    let error: any Error
    @Environment(LibraryModel.self) private var model
    @State private var confirming = false

    private var inUse: Bool {
        if case .LibraryInUse = error as? CoreError { true } else { false }
    }

    var body: some View {
        ContentUnavailableView {
            Label("The Library Can't Be Opened", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text(text(of: error))
            if !inUse { Text("Your photos and edits have not been changed.") }
        } actions: {
            Button("Try Again") { model.start() }.buttonStyle(.borderedProminent)
            if !inUse { Button("Start a New Library…") { confirming = true } }
        }
        .confirmationDialog("Start a New Library?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Start a New Library") { Task { await model.startNewLibrary() } }
        } message: {
            Text("The current library is kept under a new name in the Files app, in this app's folder.")
        }
    }
}
