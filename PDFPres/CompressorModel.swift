import AppKit
import Observation
import PDFKit
import UniformTypeIdentifiers

@Observable
@MainActor
final class CompressorModel {
    enum Phase {
        case empty
        case working
        case done(CompressionResult)
        case failed(String)
    }

    /// A célméret-keresés eredménye.
    struct TargetNote {
        let target: Int64
        let reached: Bool
    }

    private(set) var inputURL: URL?
    private(set) var originalSize: Int64 = 0
    private(set) var pageCount = 0
    private(set) var phase: Phase = .empty
    /// Az eredeti PDF az összehasonlításhoz.
    private(set) var originalDocument: PDFDocument?
    /// A legutóbbi tömörített eredmény; újratömörítés közben is látszik.
    private(set) var resultDocument: PDFDocument?
    private(set) var resultDocumentSize: Int64?
    private(set) var targetNote: TargetNote?
    private(set) var progressText: String?
    /// A legutóbb választott célméret (MB), a gomb kiemeléséhez.
    private(set) var lastTargetMegabytes: Double?

    /// 0 = legkisebb fájl, 1 = legjobb minőség
    var level: Double = 0.5 {
        didSet {
            guard oldValue != level, !isApplyingSearchResult else { return }
            targetNote = nil
            lastTargetMegabytes = nil
            scheduleCompression()
        }
    }

    private var job: Task<Void, Never>?
    private var generation = 0
    private var isApplyingSearchResult = false
    /// Az éppen megjelenített eredményfájl. Csak akkor töröljük, ha már nem látszik.
    private var shownResultURL: URL?

    /// Fekete-fehér (szürkeárnyalatos) kimenet.
    var grayscale = false {
        didSet {
            guard oldValue != grayscale, inputURL != nil else { return }
            if let lastTargetMegabytes {
                compress(toTargetMegabytes: lastTargetMegabytes)
            } else {
                scheduleCompression(immediately: true)
            }
        }
    }

    var settings: CompressionSettings { CompressionSettings(level: level, grayscale: grayscale) }

    var result: CompressionResult? {
        if case .done(let result) = phase { return result }
        return nil
    }

    var isWorking: Bool {
        if case .working = phase { return true }
        return false
    }

    /// Csak akkor menthető, ha az eredmény tényleg kisebb az eredetinél.
    var canSave: Bool {
        guard let result, !isSaving else { return false }
        return result.size < originalSize
    }

    // MARK: - Fájl betöltése

    /// Visszaáll üres állapotba (pl. ha a többfájlos módba váltunk).
    func reset() {
        job?.cancel()
        generation += 1
        inputURL = nil
        originalDocument = nil
        resultDocument = nil
        resultDocumentSize = nil
        phase = .empty
        progressText = nil
        targetNote = nil
        lastTargetMegabytes = nil
        discardShownResult()
    }

    func load(_ url: URL) {
        guard url.pathExtension.lowercased() == "pdf" else {
            phase = .failed("Csak PDF fájlt tudok megnyitni.")
            return
        }
        inputURL = url
        lastSavedURL = nil
        originalSize = PDFCompressor.fileSize(url) ?? 0
        let document = PDFDocument(url: url)
        pageCount = document?.pageCount ?? 0
        originalDocument = document
        metadataEdit = PDFMetadata.from(document?.documentAttributes)
        resultDocument = nil
        resultDocumentSize = nil
        discardShownResult()
        targetNote = nil
        lastTargetMegabytes = nil
        scheduleCompression(immediately: true)
    }

    // MARK: - Tömörítés a csúszka szerint

    private func startJob() -> Int {
        job?.cancel()
        generation += 1
        phase = .working
        progressText = nil
        return generation
    }

    private func isCurrent(_ jobGeneration: Int) -> Bool {
        jobGeneration == generation && !Task.isCancelled
    }

    private func scheduleCompression(immediately: Bool = false) {
        guard let inputURL else { return }
        let jobGeneration = startJob()
        let settings = settings

        job = Task { [weak self] in
            if !immediately {
                // Rövid várakozás, hogy a csúszka húzása közben ne fusson le minden lépésre.
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            }

            let outcome: Result<CompressionResult, Error>
            do {
                outcome = .success(try await PDFCompressor.compressInBackground(input: inputURL, settings: settings))
            } catch {
                outcome = .failure(error)
            }

            guard let self, self.isCurrent(jobGeneration) else {
                if case .success(let stale) = outcome { PDFCompressor.removeTemporary(stale.url) }
                return
            }

            switch outcome {
            case .success(let result): self.show(result)
            case .failure(let error): self.phase = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - Tömörítés célméretre

    /// Megkeresi a legjobb minőséget, amellyel a fájl még belefér a megadott méretbe.
    func compress(toTargetMegabytes megabytes: Double) {
        guard let inputURL, megabytes > 0 else { return }
        let target = TargetPresets.bytes(megabytes)
        let baseSettings = settings
        let jobGeneration = startJob()
        targetNote = nil
        lastTargetMegabytes = megabytes

        job = Task { [weak self] in
            do {
                let outcome = try await TargetSearch.run(input: inputURL, target: target, settings: baseSettings) { step in
                    guard let self, self.isCurrent(jobGeneration) else { return }
                    self.progressText = "Célméret keresése… (\(step). lépés)"
                }
                guard let self, self.isCurrent(jobGeneration) else {
                    PDFCompressor.removeTemporary(outcome.result.url)
                    return
                }
                self.progressText = nil
                self.isApplyingSearchResult = true
                self.level = outcome.level
                self.isApplyingSearchResult = false
                self.show(outcome.result)
                self.targetNote = TargetNote(target: target, reached: outcome.reached)
            } catch is CancellationError {
                // Új feladat indult, nincs teendő.
            } catch {
                guard let self, self.isCurrent(jobGeneration) else { return }
                self.progressText = nil
                self.phase = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - Eredmény kezelése

    private func show(_ result: CompressionResult) {
        lastSavedURL = nil
        let previous = shownResultURL
        phase = .done(result)
        resultDocument = PDFDocument(url: result.url)
        resultDocumentSize = result.size
        shownResultURL = result.url
        if let previous, previous != result.url { PDFCompressor.removeTemporary(previous) }
    }

    private func discardShownResult() {
        if let shownResultURL { PDFCompressor.removeTemporary(shownResultURL) }
        shownResultURL = nil
    }

    // MARK: - Mentés

    /// A legutóbb mentett fájl, a visszajelzéshez.
    private(set) var lastSavedURL: URL?

    /// Mentés közben (metaadatok esetén ez egy újabb tömörítést jelent).
    private(set) var isSaving = false

    /// Mentés egy lépésben az eredeti mellé, „név_T.pdf” néven.
    func saveNextToOriginal() {
        guard canSave, let inputURL else { return }
        save(to: OutputNaming.uniqueURL(for: inputURL), revealInFinder: false)
    }

    func presentSavePanel() {
        guard canSave, let inputURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = inputURL.deletingPathExtension().lastPathComponent + "_T.pdf"
        panel.directoryURL = inputURL.deletingLastPathComponent()
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        save(to: destination, revealInFinder: true)
    }

    private func save(to destination: URL, revealInFinder: Bool) {
        guard let result, let inputURL else { return }
        let policy = metadataPolicy
        var finalSettings = settings
        finalSettings.metadata = policy
        isSaving = true

        Task { [weak self] in
            do {
                // A metaadatok mentéskor kerülnek a fájlba: ilyenkor ugyanazzal a
                // beállítással még egyszer tömörítünk, most már az új metaadatokkal.
                let source: URL
                let isTemporary: Bool
                if policy == .keep {
                    source = result.url
                    isTemporary = false
                } else {
                    source = try await PDFCompressor.compressInBackground(input: inputURL, settings: finalSettings).url
                    isTemporary = true
                }
                defer { if isTemporary { PDFCompressor.removeTemporary(source) } }

                let fileManager = FileManager.default
                if fileManager.fileExists(atPath: destination.path) {
                    _ = try fileManager.replaceItemAt(destination, withItemAt: Self.temporaryCopy(of: source))
                } else {
                    try fileManager.copyItem(at: source, to: destination)
                }

                self?.lastSavedURL = destination
                if revealInFinder {
                    NSWorkspace.shared.activateFileViewerSelecting([destination])
                }
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = "Nem sikerült menteni"
                alert.runModal()
            }
            self?.isSaving = false
        }
    }

    /// A replaceItemAt elmozdítja a forrást, ezért egy másolatot adunk neki,
    /// így az előnézet és az újramentés továbbra is működik.
    nonisolated private static func temporaryCopy(of url: URL) throws -> URL {
        let copy = url.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".pdf")
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    // MARK: - Metaadatok

    var metadataKind: MetadataKind = .keep
    /// Átírásnál a mezők; betöltéskor az eredeti értékekkel töltjük ki.
    var metadataEdit = PDFMetadata()

    var metadataPolicy: MetadataPolicy {
        switch metadataKind {
        case .keep: .keep
        case .remove: .remove
        case .replace: .replace(metadataEdit)
        }
    }

    func cleanUpOnQuit() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PDFPres", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }
}
