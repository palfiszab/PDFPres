import AppKit
import PDFKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var app
    @State private var isDropTargeted = false

    var body: some View {
        Group {
            if let batch = app.batch {
                BatchView()
                    .environment(batch)
            } else if app.single.inputURL == nil {
                DropZone(isTargeted: isDropTargeted) { app.presentOpenPanel() }
            } else {
                SingleFileView()
            }
        }
        .environment(app.single)
        .dropDestination(for: URL.self) { urls, _ in
            let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
            guard !pdfs.isEmpty else { return false }
            app.open(pdfs)
            return true
        } isTargeted: { isDropTargeted = $0 }
    }
}

// MARK: - Egy fájl

private struct SingleFileView: View {
    @Environment(CompressorModel.self) private var model

    var body: some View {
        HSplitView {
            ControlPanel()
                .frame(minWidth: 290, idealWidth: 310, maxWidth: 380)
            CompareView()
                .frame(minWidth: 420)
                .overlay(alignment: .bottom) {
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

// MARK: - Üres állapot

private struct DropZone: View {
    let isTargeted: Bool
    let openAction: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
            Text("Húzz ide egy vagy több PDF-et")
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
    @Environment(AppModel.self) private var app
    @Environment(CompressorModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            ScrollView {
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

                    Toggle("Fekete-fehér (szürkeárnyalatos)", isOn: $model.grayscale)
                        .help("A színes képeket és szöveget szürkévé alakítja. Szkennelt dokumentumoknál sokat csökkent a méreten.")
                        .disabled(!PDFCompressor.isGrayscaleAvailable)

                    Divider()

                    TargetSizeSection()

                    Divider()

                    MetadataSection(
                        kind: Binding(get: { model.metadataKind }, set: { model.metadataKind = $0 }),
                        fields: [
                            MetadataField(label: "Cím", placeholder: "Dokumentum címe", text: metadataBinding(\.title)),
                            MetadataField(label: "Szerző", placeholder: "Név", text: metadataBinding(\.author)),
                            MetadataField(label: "Tárgy", placeholder: "Rövid leírás", text: metadataBinding(\.subject)),
                            MetadataField(label: "Kulcsszavak", placeholder: "vesszővel elválasztva", text: metadataBinding(\.keywords)),
                        ],
                        note: metadataNote
                    )

                    Divider()

                    ResultView()
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                if let saved = model.lastSavedURL {
                    HStack(spacing: 6) {
                        Label("Mentve: \(saved.lastPathComponent)", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Megjelenítés") {
                            NSWorkspace.shared.activateFileViewerSelecting([saved])
                        }
                        .buttonStyle(.link)
                    }
                    .font(.caption)
                }

                Button {
                    model.saveNextToOriginal()
                } label: {
                    Label("Mentés az eredeti mellé", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canSave)
                .help("„név_T.pdf” néven, az eredeti fájl mappájába (⇧⌘S)")

                HStack {
                    Button("Másik fájl…") { app.presentOpenPanel() }
                        .help("Több fájl kijelölésekor a többfájlos módba vált.")
                    Spacer()
                    Button("Mentés másként…") { model.presentSavePanel() }
                        .disabled(!model.canSave)
                }
            }
            .padding(20)
        }
    }

    private func metadataBinding(_ keyPath: WritableKeyPath<PDFMetadata, String?>) -> Binding<String> {
        Binding(
            get: { model.metadataEdit[keyPath: keyPath] ?? "" },
            set: { model.metadataEdit[keyPath: keyPath] = $0 }
        )
    }

    private var metadataNote: String {
        switch model.metadataKind {
        case .keep: "Az eredeti cím, szerző, tárgy és kulcsszavak megmaradnak."
        case .remove: "Mentéskor törli a címet, a szerzőt, a tárgyat és a kulcsszavakat."
        case .replace: "Mentéskor kerül a fájlba. Az üresen hagyott mező törlődik."
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Célméret")
                .font(.headline)

            TargetPresetGrid(
                selected: model.lastTargetMegabytes,
                isEnabled: { TargetPresets.bytes($0) < model.originalSize },
                action: { megabytes in
                    model.compress(toTargetMegabytes: megabytes)
                }
            )

            CustomTargetField { megabytes in
                model.compress(toTargetMegabytes: megabytes)
            }

            Text("A legjobb minőséget keresi, ami még belefér.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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
