import AppKit
import Observation
import UniformTypeIdentifiers

/// Eldönti, hogy egy- vagy többfájlos módban vagyunk.
@Observable
@MainActor
final class AppModel {
    let single = CompressorModel()
    private(set) var batch: BatchModel?

    /// Egy PDF: egyfájlos mód. Több PDF: többfájlos mód.
    func open(_ urls: [URL]) {
        let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
        guard !pdfs.isEmpty else { return }

        if let batch {
            batch.add(pdfs)
        } else if pdfs.count == 1 {
            single.load(pdfs[0])
        } else {
            // Ha már nyitva volt egy fájl, az is bekerül a listába.
            let current = single.inputURL.map { [$0] } ?? []
            single.reset()
            batch = BatchModel(urls: current + pdfs)
        }
    }

    /// Egy fájl kiemelése a listából egyfájlos finomhangolásra.
    func openSingle(_ url: URL) {
        closeBatch()
        single.load(url)
    }

    func closeBatch() {
        batch?.discardResults()
        batch = nil
    }

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Több fájlt is kijelölhetsz (⌘-kattintás)."
        if panel.runModal() == .OK {
            open(panel.urls)
        }
    }

    var canSave: Bool {
        if let batch { return !batch.isRunning && batch.savableCount > 0 && !batch.isStale }
        return single.canSave
    }

    func saveNextToOriginal() {
        if let batch {
            batch.saveAllNextToOriginals()
        } else {
            single.saveNextToOriginal()
        }
    }

    func save() {
        if let batch {
            batch.presentSaveAllPanel()
        } else {
            single.presentSavePanel()
        }
    }

    func cleanUpOnQuit() {
        batch?.cancel()
        single.cleanUpOnQuit()
    }
}
