import AppKit
import Observation

/// Több PDF tömörítése egyszerre, ugyanazzal a beállítással.
@Observable
@MainActor
final class BatchModel {
    enum Mode: String, CaseIterable, Identifiable {
        case quality = "Minőség"
        case target = "Célméret"
        var id: Self { self }
    }

    enum ItemState {
        case waiting
        case working(String?)
        case done(CompressionResult, reached: Bool?)
        case failed(String)
    }

    struct Item: Identifiable {
        let id = UUID()
        let url: URL
        let originalSize: Int64
        var state: ItemState = .waiting

        var name: String { url.lastPathComponent }

        var result: CompressionResult? {
            if case .done(let result, _) = state { return result }
            return nil
        }

        /// Csak akkor mentjük, ha tényleg kisebb lett.
        var isSavable: Bool {
            guard let result else { return false }
            return result.size < originalSize
        }
    }

    private(set) var items: [Item] = []
    private(set) var isRunning = false
    /// Igaz, ha a beállítás a legutóbbi futás óta változott.
    private(set) var isStale = false

    var mode: Mode = .quality { didSet { markStale() } }
    var level: Double = 0.5 { didSet { markStale() } }
    var targetMegabytes: Double = 1 { didSet { markStale() } }

    private var job: Task<Void, Never>?
    private var runID = 0

    init(urls: [URL]) {
        add(urls)
    }

    var grayscale = false { didSet { markStale() } }

    // Metaadatok: többfájlos módban a cím fájlonként megmarad.
    var metadataKind: MetadataKind = .keep { didSet { markStale() } }
    var metadataAuthor = "" { didSet { markStale() } }
    var metadataSubject = "" { didSet { markStale() } }
    var metadataKeywords = "" { didSet { markStale() } }

    var metadataPolicy: MetadataPolicy {
        switch metadataKind {
        case .keep: .keep
        case .remove: .remove
        case .replace:
            .replace(PDFMetadata(title: nil, author: metadataAuthor, subject: metadataSubject, keywords: metadataKeywords))
        }
    }

    var settings: CompressionSettings { CompressionSettings(level: level, grayscale: grayscale) }

    var hasResults: Bool { items.contains { $0.result != nil } }
    var savableCount: Int { items.filter(\.isSavable).count }
    var finishedCount: Int {
        items.filter {
            switch $0.state {
            case .done, .failed: true
            default: false
            }
        }.count
    }

    var totalOriginal: Int64 { items.reduce(0) { $0 + $1.originalSize } }

    /// Az eredmények összege; ahol nincs kisebb eredmény, ott az eredeti méret számít.
    var totalResult: Int64 {
        items.reduce(0) { sum, item in
            sum + (item.isSavable ? item.result!.size : item.originalSize)
        }
    }

    // MARK: - Lista

    func add(_ urls: [URL]) {
        let known = Set(items.map(\.url))
        let newItems = urls
            .filter { $0.pathExtension.lowercased() == "pdf" && !known.contains($0) }
            .map { Item(url: $0, originalSize: PDFCompressor.fileSize($0) ?? 0) }
        items.append(contentsOf: newItems)
        if hasResults, !newItems.isEmpty { isStale = true }
    }

    func remove(_ id: Item.ID) {
        guard !isRunning, let index = items.firstIndex(where: { $0.id == id }) else { return }
        if let result = items[index].result { PDFCompressor.removeTemporary(result.url) }
        items.remove(at: index)
    }

    /// A csúszka mozgatása: minőség szerinti tömörítés.
    func setLevel(_ newLevel: Double) {
        level = newLevel
        mode = .quality
    }

    /// Célméret gomb vagy saját érték: célméret szerinti tömörítés.
    func setTarget(_ megabytes: Double) {
        targetMegabytes = megabytes
        mode = .target
    }

    private func markStale() {
        if hasResults || isRunning { isStale = true }
    }

    // MARK: - Futtatás

    func start() {
        guard !isRunning, !items.isEmpty else { return }
        cancel()
        for index in items.indices {
            if let result = items[index].result { PDFCompressor.removeTemporary(result.url) }
            items[index].state = .waiting
        }
        isRunning = true
        isStale = false
        saveMessage = nil
        runID += 1
        let currentRun = runID

        let mode = mode
        let settings = CompressionSettings(level: level, grayscale: grayscale, metadata: metadataPolicy)
        let target = TargetPresets.bytes(targetMegabytes)

        job = Task { [weak self] in
            guard let self else { return }
            // Egyszerre egy fájl: így a gép többi része is használható marad.
            for item in self.items {
                if Task.isCancelled || self.runID != currentRun { break }
                await self.process(item.id, url: item.url, mode: mode, settings: settings, target: target)
            }
            if self.runID == currentRun { self.isRunning = false }
        }
    }

    func cancel() {
        runID += 1
        job?.cancel()
        job = nil
        isRunning = false
        for index in items.indices {
            if case .working = items[index].state { items[index].state = .waiting }
        }
    }

    private func process(_ id: Item.ID, url: URL, mode: Mode, settings: CompressionSettings, target: Int64) async {
        update(id, .working(nil))
        do {
            switch mode {
            case .quality:
                let result = try await PDFCompressor.compressInBackground(input: url, settings: settings)
                if Task.isCancelled {
                    PDFCompressor.removeTemporary(result.url)
                    throw CancellationError()
                }
                update(id, .done(result, reached: nil))
            case .target:
                let outcome = try await TargetSearch.run(input: url, target: target, settings: settings) { [weak self] step in
                    self?.update(id, .working("\(step). lépés"))
                }
                if Task.isCancelled {
                    PDFCompressor.removeTemporary(outcome.result.url)
                    throw CancellationError()
                }
                update(id, .done(outcome.result, reached: outcome.reached))
            }
        } catch is CancellationError {
            update(id, .waiting)
        } catch {
            update(id, .failed(error.localizedDescription))
        }
    }

    private func update(_ id: Item.ID, _ state: ItemState) {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            // Közben eltávolították: az eredményt eldobjuk.
            if case .done(let result, _) = state { PDFCompressor.removeTemporary(result.url) }
            return
        }
        items[index].state = state
    }

    // MARK: - Mentés

    /// A legutóbbi mentés eredménye, a panelen megjelenítve.
    private(set) var saveMessage: String?

    /// Mindegyik fájlt a saját eredetije mellé menti, „név_T.pdf” néven.
    func saveAllNextToOriginals() {
        guard !isRunning, savableCount > 0 else { return }
        save(into: nil)
    }

    /// Mappát kér, és oda menti az összes kisebbre sikerült fájlt.
    func presentSaveAllPanel() {
        guard !isRunning, savableCount > 0 else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Mentés ide"
        panel.message = "Válaszd ki, hová mentsem a tömörített PDF-eket."
        panel.directoryURL = items.first?.url.deletingLastPathComponent()
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        save(into: folder)
    }

    /// `folder == nil`: mindegyik az eredetije mellé kerül.
    private func save(into folder: URL?) {
        var saved: [URL] = []
        var failures: [String] = []
        for item in items where item.isSavable {
            guard let result = item.result else { continue }
            let destination = OutputNaming.uniqueURL(for: item.url, in: folder)
            do {
                try FileManager.default.copyItem(at: result.url, to: destination)
                saved.append(destination)
            } catch {
                failures.append("\(item.name): \(error.localizedDescription)")
            }
        }

        let skipped = items.count - savableCount
        var message = "\(saved.count) fájl mentve" + (folder == nil ? " az eredetik mellé" : "")
        if skipped > 0 {
            message += ", \(skipped) kihagyva (nem lett kisebb vagy hiba)"
        }
        saveMessage = message

        if folder != nil, !saved.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(saved)
        }

        if !failures.isEmpty {
            let alert = NSAlert()
            alert.messageText = "\(failures.count) fájlt nem sikerült menteni"
            alert.informativeText = failures.joined(separator: "\n")
            alert.runModal()
        }
    }

    func discardResults() {
        cancel()
        for item in items {
            if let result = item.result { PDFCompressor.removeTemporary(result.url) }
        }
    }
}
