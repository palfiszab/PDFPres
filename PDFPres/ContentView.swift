import PDFKit
import SwiftUI

struct ContentView: View {
    @Environment(CompressorModel.self) private var model
    @State private var isDropTargeted = false

    var body: some View {
        Group {
            if model.inputURL == nil {
                DropZone(isTargeted: isDropTargeted) { model.presentOpenPanel() }
            } else {
                HSplitView {
                    ControlPanel()
                        .frame(minWidth: 280, idealWidth: 300, maxWidth: 360)
                    PDFPreview(document: model.preview)
                        .frame(minWidth: 360)
                        .overlay(alignment: .top) {
                            if model.isWorking {
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(8)
                                    .background(.regularMaterial, in: Capsule())
                                    .padding(10)
                            }
                        }
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) else { return false }
            model.load(url)
            return true
        } isTargeted: { isDropTargeted = $0 }
    }
}

// MARK: - Üres állapot

private struct DropZone: View {
    let isTargeted: Bool
    let openAction: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
            Text("Húzz ide egy PDF-et")
                .font(.title2.weight(.semibold))
            Text("vagy")
                .foregroundStyle(.secondary)
            Button("Fájl kiválasztása…", action: openAction)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
                .padding(24)
        }
    }
}

// MARK: - Vezérlők

private struct ControlPanel: View {
    @Environment(CompressorModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(alignment: .leading, spacing: 20) {
            fileInfo

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Tömörítés")
                    .font(.headline)
                Slider(value: $model.level, in: 0...1) {
                    EmptyView()
                } minimumValueLabel: {
                    Image(systemName: "doc.zipper").help("Legkisebb fájl")
                } maximumValueLabel: {
                    Image(systemName: "photo").help("Legjobb minőség")
                }
                HStack {
                    Text("Kisebb fájl")
                    Spacer()
                    Text("Jobb minőség")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Text("JPEG minőség \(Int(model.settings.jpegQuality * 100))% · képek legfeljebb \(model.settings.maxImagePixels) px")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Divider()

            TargetSizeSection()

            Divider()

            ResultView()

            Spacer()

            HStack {
                Button("Másik fájl…") { model.presentOpenPanel() }
                Spacer()
                Button("Mentés…") { model.presentSavePanel() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSave)
            }
        }
        .padding(20)
    }

    private var fileInfo: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.inputURL?.lastPathComponent ?? "")
                .font(.headline)
                .lineLimit(2)
                .truncationMode(.middle)
            Text("\(model.pageCount) oldal · \(model.originalSize.formatted(.byteCount(style: .file)))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

private struct TargetSizeSection: View {
    @Environment(CompressorModel.self) private var model
    @State private var customMegabytes: Double?

    private let presets: [(megabytes: Double, help: String)] = [
        (2, "Űrlapok, hivatali feltöltések"),
        (5, "Webes feltöltés"),
        (10, "E-mail melléklet"),
        (25, "Gmail mellékletkorlát"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Célméret")
                .font(.headline)

            HStack(spacing: 6) {
                ForEach(presets, id: \.megabytes) { preset in
                    Button("\(Int(preset.megabytes)) MB") {
                        model.compress(toTargetMegabytes: preset.megabytes)
                    }
                    .help(preset.help)
                    .disabled(!isUseful(preset.megabytes))
                }
            }
            .controlSize(.small)

            HStack(spacing: 6) {
                TextField("pl. 3,5", value: $customMegabytes, format: .number)
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(runCustom)
                Text("MB")
                Button("Keresés", action: runCustom)
                    .disabled((customMegabytes ?? 0) <= 0)
            }
            .controlSize(.small)

            Text("A legjobb minőséget keresi, ami még belefér.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Csak akkor érdemes, ha a cél kisebb az eredeti fájlnál.
    private func isUseful(_ megabytes: Double) -> Bool {
        Int64(megabytes * 1_000_000) < model.originalSize
    }

    private func runCustom() {
        guard let customMegabytes, customMegabytes > 0 else { return }
        model.compress(toTargetMegabytes: customMegabytes)
    }
}

private struct ResultView: View {
    @Environment(CompressorModel.self) private var model

    var body: some View {
        switch model.phase {
        case .empty:
            EmptyView()

        case .working:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(model.progressText ?? "Tömörítés…").foregroundStyle(.secondary)
            }

        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)

        case .done(let result):
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(result.size.formatted(.byteCount(style: .file)))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if let savings {
                        Text(savings)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.green)
                            .monospacedDigit()
                    }
                }
                if let note = model.targetNote {
                    let target = note.target.formatted(.byteCount(style: .file))
                    if note.reached {
                        Label("Célméret teljesítve: legfeljebb \(target)", systemImage: "checkmark.circle")
                            .font(.callout)
                            .foregroundStyle(.green)
                    } else {
                        Label("Ennél kisebbre nem tömöríthető (célméret: \(target))", systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                }
                if result.size >= model.originalSize {
                    Text("Ez a PDF már tömör, az eredeti a kisebb. Próbáld a csúszkát balra húzni.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if !result.keepsStructure {
                    Label("A linkek és könyvjelzők ebben a változatban nem maradnak meg.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var savings: String? {
        guard let result = model.result, model.originalSize > 0, result.size < model.originalSize else { return nil }
        let percent = 100 - Double(result.size) / Double(model.originalSize) * 100
        return "−\(Int(percent.rounded()))%"
    }
}

// MARK: - PDF előnézet

struct PDFPreview: NSViewRepresentable {
    let document: PDFDocument?

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .underPageBackgroundColor
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        guard view.document !== document else { return }
        // Ugyanazon az oldalon maradunk, hogy könnyű legyen összevetni a minőséget.
        let pageIndex = view.currentPage.flatMap { page in view.document?.index(for: page) }
        view.document = document
        if let pageIndex, let page = document?.page(at: pageIndex) {
            view.go(to: page)
        }
    }
}
