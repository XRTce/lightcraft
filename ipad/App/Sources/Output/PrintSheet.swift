import PDFKit
import SwiftUI
import UIKit

/// Photos on paper: one per page or as a contact sheet, to a printer or as a PDF.
struct PrintSheet: View {
    let photos: [UInt64]
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var settings = PageSettings()
    @State private var papers: [Paper] = []
    @State private var preview: PDFDocument?
    @State private var problem: String?
    @State private var isPreparing = false
    @State private var shared: ExportModel.Shared?
    /// Holds this sheet's files.
    @State private var staging: URL?

    private nonisolated struct Paper: Decodable, Identifiable, Hashable { let name: String; let width: Double; let height: Double; var id: String { name } }
    private nonisolated struct Current: Decodable { let papers: [Paper] }

    var body: some View {
        NavigationStack {
            GeometryReader { window in
                let wide = window.size.width > 700
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    page.frame(maxWidth: .infinity, maxHeight: .infinity)
                    form.frame(width: wide ? 340 : nil, height: wide ? nil : window.size.height * 0.5)
                }
            }
            .navigationTitle(photos.count == 1 ? "Print Photo" : "Print \(photos.count) Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Share PDF", systemImage: "square.and.arrow.up") { prepare { shared = .init(files: [$0], folder: nil) } }
                        .disabled(isPreparing || preview == nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Print") { prepare(show) }
                        .disabled(isPreparing || preview == nil)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("print-start")
                }
            }
        }
        .task {
            staging = try? Staging.make()
            settings = UserDefaults.standard.data(forKey: "pageSettings").flatMap { try? JSONDecoder().decode(PageSettings.self, from: $0) } ?? PageSettings()
            papers = await library.ask(.printSettings, as: Current.self)?.papers ?? []
        }
        .task(id: Look(settings: settings, isReady: staging != nil)) { await showPreview() }
        .sheet(item: $shared) { ShareSheet(files: $0.files) }
        .onDisappear { Staging.remove(staging) }
    }

    @State private var paperChoice = PaperChoice()
    private struct Look: Equatable { let settings: PageSettings; let isReady: Bool }

    private var page: some View {
        ZStack {
            if let preview { PDFPageView(document: preview).accessibilityLabel("Preview of the first page").accessibilityIdentifier("print-preview") }
            if let problem {
                ContentUnavailableView("No Preview", systemImage: "exclamationmark.triangle", description: Text(problem))
            } else if preview == nil {
                ProgressView()
            }
            if isPreparing {
                let task = library.tasks.first { $0.kind == "print" }
                ProgressView(value: Double(task?.done ?? 0), total: Double(max(task?.total ?? 1, 1))) { Text("Preparing Pages…") }
                    .padding().frame(maxWidth: 280).background(.regularMaterial, in: .rect(cornerRadius: 12))
            }
        }
    }

    private var form: some View {
        Form {
            Picker("Layout", selection: $settings.layout) {
                Text("One per Page").tag(PageSettings.Layout.photos)
                Text("Contact Sheet").tag(PageSettings.Layout.contactSheet)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("print-layout")
            Section("Page") {
                Picker("Paper", selection: $settings.paper) {
                    ForEach(settings.layout == .contactSheet ? papers.filter { PageSettings.sheetPapers.contains($0.name) } : papers) { paper in
                        Text(paper.name.count <= 3 ? paper.name.uppercased() : paper.name.capitalized).tag(paper.name)
                    }
                }
                Picker("Orientation", selection: $settings.landscape) {
                    Text("Portrait").tag(false)
                    Text("Landscape").tag(true)
                }
            }
            if settings.layout == .contactSheet {
                Section("Contact Sheet") {
                    Stepper("Columns: \(settings.columns)", value: $settings.columns, in: 1...8)
                    Stepper("Rows: \(settings.rows)", value: $settings.rows, in: 1...10)
                    Toggle("File Names", isOn: $settings.captions)
                }
            } else {
                Section("Photo") {
                    Picker("Margins", selection: $settings.margin) {
                        ForEach([0, 0.125, 0.25, 0.5, 1, 1.5], id: \.self) { inches in Text(length(inches)).tag(inches) }
                    }
                    Toggle("Fill the Page", isOn: $settings.fills)
                    Toggle("Turn to Fit", isOn: $settings.turns)
                    Toggle("Crop Marks", isOn: $settings.cropMarks)
                    Picker("Sharpening", selection: $settings.sharpening) {
                        Text("Off").tag("off")
                        Text("Low").tag("low")
                        Text("Standard").tag("standard")
                        Text("High").tag("high")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.layout) {
            if settings.layout == .contactSheet, !PageSettings.sheetPapers.contains(settings.paper) { settings.paper = PageSettings.sheetPapers[0] }
        }
    }

    private func length(_ inches: Double) -> String {
        let measure = Measurement(value: inches, unit: UnitLength.inches)
        return Locale.current.measurementSystem == .metric
            ? measure.converted(to: .millimeters).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
            : measure.formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }

    private func write(_ file: URL, preview: Bool) async throws {
        guard let engine = library.engine else { return }
        if settings.layout == .contactSheet {
            let shown = preview ? Array(photos.prefix(settings.columns * settings.rows)) : photos
            try await engine.contactSheetPDF(shown, options: settings.sheetParameters, to: file)
        } else {
            try await engine.run(.setPrint(settings.printParameters))
            try await engine.printPDF(photos, to: file, preview: preview)
        }
    }

    private func showPreview() async {
        guard let staging else { return }
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "pageSettings")
        let file = staging.appending(path: "\(UUID().uuidString).pdf")
        do {
            try await write(file, preview: true)
            guard !Task.isCancelled else { return }
            (preview, problem) = (PDFDocument(url: file), nil)
        } catch {
            guard !Task.isCancelled else { return }
            (preview, problem) = (nil, text(of: error))
        }
    }

    /// Write all pages, then `use` the file.
    private func prepare(_ use: @escaping (URL) -> Void) {
        guard let file = staging?.appending(path: "LightCraft.pdf") else { return }
        isPreparing = true
        Task {
            await library.report {
                try await write(file, preview: false)
                use(file)
            }
            isPreparing = false
        }
    }

    private func show(_ file: URL) {
        let printer = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.jobName = "LightCraft"
        info.outputType = .photo
        info.orientation = settings.landscape ? .landscape : .portrait
        printer.printInfo = info
        printer.printingItem = file
        // (the printer's paper nearest to the page, not its standard one)
        paperChoice.page = CGPDFDocument(file as CFURL)?.page(at: 1)?.getBoxRect(.mediaBox).size ?? .zero
        printer.delegate = paperChoice
        guard let view = Self.frontView else { return }
        printer.present(from: CGRect(x: view.bounds.midX, y: view.bounds.minY + 44, width: 1, height: 1), in: view, animated: true) { _, _, error in
            if let error { library.failure = error.localizedDescription }
        }
    }

    private static var frontView: UIView? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var controller = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow?.rootViewController
        while let next = controller?.presentedViewController { controller = next }
        return controller?.view
    }
}

private struct PDFPageView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePage
        view.autoScales = true
        view.backgroundColor = .secondarySystemBackground
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        guard view.document !== document else { return }
        view.document = document
        view.autoScales = true
    }
}

private final class PaperChoice: NSObject, UIPrintInteractionControllerDelegate {
    /// In points.
    var page = CGSize.zero

    func printInteractionController(_ controller: UIPrintInteractionController, choosePaper papers: [UIPrintPaper]) -> UIPrintPaper {
        .bestPaper(forPageSize: page, withPapersFrom: papers)
    }
}
