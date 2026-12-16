import AppKit
import SwiftUI

/// Több fájl egyszerre: bal oldalon a beállítások, jobb oldalon a lista.
struct BatchView: View {
    var body: some View {
        HSplitView {
            BatchControlPanel()
                .frame(minWidth: 290, idealWidth: 310, maxWidth: 380)
            BatchTable()
                .frame(minWidth: 420)
        }
    }
}

// MARK: - Beállítások

private struct BatchControlPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(BatchModel.self) private var batch

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(batch.items.count) PDF")
                            .font(.headline)
                        Text("Összesen \(batch.totalOriginal.formatted(.byteCount(style: .file)))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tömörítés")
                            .font(.headline)
                        Slider(value: levelBinding, in: 0...1) {
                            EmptyView()
                        } minimumValueLabel: {
                            Image(systemName: "doc.zipper").help("Legkisebb fájl")
                        } maximumValueLabel: {
                            Image(systemName: "photo").help("Legjobb minőség")
                        }
                        .opacity(batch.mode == .quality ? 1 : 0.5)
                        HStack {
                            Text("Kisebb fájl")
                            Spacer()
                            Text("Jobb minőség")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Toggle("Fekete-fehér (szürkeárnyalatos)", isOn: grayscaleBinding)
                        .help("A színes képeket és szöveget szürkévé alakítja. Szkennelt dokumentumoknál sokat csökkent a méreten.")
                        .disabled(!PDFCompressor.isGrayscaleAvailable)

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Célméret fájlonként")
                            .font(.headline)
                        TargetPresetGrid(
                            selected: batch.mode == .target ? batch.targetMegabytes : nil,
                            action: { megabytes in batch.setTarget(megabytes) }
                        )
                        CustomTargetField(buttonTitle: "Beállít", action: { megabytes in
                            batch.setTarget(megabytes)
                        })
                    }

                    Divider()

                    MetadataSection(
                        kind: Binding(get: { batch.metadataKind }, set: { batch.metadataKind = $0 }),
                        fields: [
                            MetadataField(label: "Szerző", placeholder: "Név", text: Binding(get: { batch.metadataAuthor }, set: { batch.metadataAuthor = $0 })),
                            MetadataField(label: "Tárgy", placeholder: "Rövid leírás", text: Binding(get: { batch.metadataSubject }, set: { batch.metadataSubject = $0 })),
                            MetadataField(label: "Kulcsszavak", placeholder: "vesszővel elválasztva", text: Binding(get: { batch.metadataKeywords }, set: { batch.metadataKeywords = $0 })),
                        ],
                        note: batchMetadataNote
                    )

                    Divider()

                    Label(settingSummary, systemImage: batch.mode == .quality ? "slider.horizontal.3" : "target")
                        .font(.callout)
                        .monospacedDigit()

                    runSection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                if let message = batch.saveMessage {
                    Label(message, systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                Button {
                    batch.saveAllNextToOriginals()
                } label: {
                    Label("Mentés az eredetik mellé", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(!app.canSave)
                .help("Mindegyik „név_T.pdf” néven a saját eredetije mellé kerül (⇧⌘S)")

                HStack {
                    Button("Vissza") { app.closeBatch() }
                        .help("Lista bezárása")
                    Button("Hozzáadás…") { app.presentOpenPanel() }
                        .disabled(batch.isRunning)
                    Spacer()
                    Button("Mentés mappába…") { batch.presentSaveAllPanel() }
                        .disabled(!app.canSave)
                }
            }
            .padding(20)
        }
    }

    private var batchMetadataNote: String {
        switch batch.metadataKind {
        case .keep: "Az eredeti metaadatok megmaradnak."
        case .remove: "Minden fájlból törli a címet, a szerzőt, a tárgyat és a kulcsszavakat."
        case .replace: "Minden fájlra ezeket írja; a címek fájlonként megmaradnak. Az üresen hagyott mező törlődik."
        }
    }

    private var grayscaleBinding: Binding<Bool> {
        Binding(get: { batch.grayscale }, set: { batch.grayscale = $0 })
    }

    /// A csúszka mozgatása visszavált minőség szerinti módra.
    private var levelBinding: Binding<Double> {
        Binding(get: { batch.level }, set: { batch.setLevel($0) })
    }

    private var settingSummary: String {
        var parts = [modeSummary]
        if batch.grayscale { parts.append("fekete-fehér") }
        switch batch.metadataKind {
        case .keep: break
        case .remove: parts.append("metaadatok törlése")
        case .replace: parts.append("metaadatok átírása")
        }
        return parts.joined(separator: " · ")
    }

    private var modeSummary: String {
        switch batch.mode {
        case .quality:
            "Minőség szerint: JPEG \(Int(batch.settings.jpegQuality * 100))%, képek max. \(batch.settings.maxImagePixels) px"
        case .target:
            "Célméret: fájlonként legfeljebb \(TargetPresets.label(batch.targetMegabytes))"
        }
    }

    @ViewBuilder
    private var runSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if batch.isRunning {
                ProgressView(value: Double(batch.finishedCount), total: Double(max(batch.items.count, 1))) {
                    Text("Tömörítés… \(batch.finishedCount) / \(batch.items.count)")
                        .monospacedDigit()
                }
                Button("Leállítás") { batch.cancel() }
            } else {
                Button {
                    batch.start()
                } label: {
                    Label(batch.hasResults ? "Újratömörítés" : "Tömörítés indítása", systemImage: "play.fill")
                }
                .controlSize(.large)
                .disabled(batch.items.isEmpty)
            }

            if batch.isStale, !batch.isRunning {
                Label("A beállítás vagy a lista változott. Indítsd újra a tömörítést.", systemImage: "arrow.clockwise")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if batch.hasResults {
                totals
            }
        }
    }

    private var totals: some View {
        let original = batch.totalOriginal
        let result = batch.totalResult
        let percent = original > 0 ? 100 - Double(result) / Double(original) * 100 : 0
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(result.formatted(.byteCount(style: .file)))
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                if percent >= 0.5 {
                    Text("−\(Int(percent.rounded()))%")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }
            .monospacedDigit()
            Text("\(batch.savableCount) fájl lett kisebb")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Lista

private struct BatchTable: View {
    @Environment(AppModel.self) private var app
    @Environment(BatchModel.self) private var batch
    @State private var selection = Set<BatchModel.Item.ID>()

    var body: some View {
        Table(batch.items, selection: $selection) {
            TableColumn("Fájl") { item in
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.url.path)
            }
            .width(min: 160, ideal: 240)

            TableColumn("Eredeti") { item in
                Text(item.originalSize.formatted(.byteCount(style: .file)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 75)

            TableColumn("Tömörített") { item in
                if let result = item.result {
                    Text(result.size.formatted(.byteCount(style: .file)))
                        .monospacedDigit()
                }
            }
            .width(min: 60, ideal: 80)

            TableColumn("Állapot") { item in
                StatusCell(item: item)
            }
            .width(min: 120, ideal: 170)
        }
        .contextMenu(forSelectionType: BatchModel.Item.ID.self) { ids in
            if ids.count == 1, let id = ids.first, let item = batch.items.first(where: { $0.id == id }) {
                Button("Megnyitás egyesével (finomhangolás)") { app.openSingle(item.url) }
                Button("Megjelenítés a Finderben") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                }
            }
            Button("Eltávolítás a listából") {
                ids.forEach { batch.remove($0) }
                selection.subtract(ids)
            }
            .disabled(batch.isRunning)
        } primaryAction: { ids in
            if let id = ids.first, let item = batch.items.first(where: { $0.id == id }) {
                app.openSingle(item.url)
            }
        }
        .onDeleteCommand {
            guard !batch.isRunning else { return }
            selection.forEach { batch.remove($0) }
            selection.removeAll()
        }
        .overlay(alignment: .bottom) {
            Text("Dupla kattintás: finomhangolás egyesével · Húzz ide további PDF-eket")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
        }
    }
}

private struct StatusCell: View {
    let item: BatchModel.Item

    var body: some View {
        switch item.state {
        case .waiting:
            Text("Várakozik")
                .foregroundStyle(.secondary)

        case .working(let detail):
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(detail ?? "Tömörítés…")
                    .foregroundStyle(.secondary)
            }

        case .done(let result, let reached):
            if result.size >= item.originalSize {
                Label("Nem lett kisebb", systemImage: "equal.circle")
                    .foregroundStyle(.secondary)
            } else if reached == false {
                Label("\(savings(result)) · cél nem érhető el", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            } else {
                Label(savings(result), systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                    .monospacedDigit()
            }

        case .failed(let message):
            Label("Hiba", systemImage: "xmark.octagon")
                .foregroundStyle(.red)
                .help(message)
        }
    }

    private func savings(_ result: CompressionResult) -> String {
        guard item.originalSize > 0 else { return "" }
        let percent = 100 - Double(result.size) / Double(item.originalSize) * 100
        return "−\(Int(percent.rounded()))%"
    }
}
