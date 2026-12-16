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

    private(set) var inputURL: URL?
    private(set) var originalSize: Int64 = 0
    private(set) var pageCount = 0
    private(set) var phase: Phase = .empty
    private(set) var preview: PDFDocument?

    /// 0 = legkisebb fájl, 1 = legjobb minőség
    var level: Double = 0.5 {
        didSet { if oldValue != level { scheduleCompression() } }
    }

    private var job: Task<Void, Never>?
    private var generation = 0

    var settings: CompressionSettings { CompressionSettings(level: level) }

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
        guard let result else { return false }
        return result.size < originalSize
    }

    // MARK: - Fájl betöltése

    func load(_ url: URL) {
        guard url.pathExtension.lowercased() == "pdf" else {
            phase = .failed("Csak PDF fájlt tudok megnyitni.")
            return
        }
        cleanUpResult()
        inputURL = url
        originalSize = PDFCompressor.fileSize(url) ?? 0
        let document = PDFDocument(url: url)
        pageCount = document?.pageCount ?? 0
        preview = document
        scheduleCompression(immediately: true)
    }

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            load(url)
        }
    }

    // MARK: - Tömörítés

    private func scheduleCompression(immediately: Bool = false) {
        guard let inputURL else { return }
        job?.cancel()
        generation += 1
        let currentGeneration = generation
        let settings = settings
        phase = .working

        job = Task { [weak self] in
            if !immediately {
                // Rövid várakozás, hogy a csúszka húzása közben ne fusson le minden lépésre.
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            }

            let outcome: Result<CompressionResult, Error> = await Task.detached(priority: .userInitiated) {
                Result { try PDFCompressor.compress(input: inputURL, settings: settings) }
            }.value

            guard let self else { return }
            guard currentGeneration == self.generation else {
                // Közben elavult az eredmény: eltakarítjuk.
                if case .success(let stale) = outcome {
                    try? FileManager.default.removeItem(at: stale.url)
                }
                return
            }

            switch outcome {
            case .success(let result):
                self.cleanUpResult()
                self.phase = .done(result)
                self.preview = PDFDocument(url: result.url)
            case .failure(let error):
                self.phase = .failed(error.localizedDescription)
            }
        }
    }

    private func cleanUpResult() {
        if let result {
            try? FileManager.default.removeItem(at: result.url)
        }
    }

    // MARK: - Mentés

    func presentSavePanel() {
        guard canSave, let result, let inputURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = inputURL.deletingPathExtension().lastPathComponent + " (tömörített).pdf"
        panel.directoryURL = inputURL.deletingLastPathComponent()
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        do {
            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: copyToTemporary(result.url))
            } else {
                try fileManager.copyItem(at: result.url, to: destination)
            }
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Nem sikerült menteni"
            alert.runModal()
        }
    }

    /// A replaceItemAt elmozdítja a forrást, ezért egy másolatot adunk neki,
    /// így az előnézet és az újramentés továbbra is működik.
    private func copyToTemporary(_ url: URL) throws -> URL {
        let copy = url.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".pdf")
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    func cleanUpOnQuit() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PDFPres", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }
}
