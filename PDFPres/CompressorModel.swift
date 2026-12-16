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
    private(set) var preview: PDFDocument?
    private(set) var targetNote: TargetNote?
    private(set) var progressText: String?

    /// 0 = legkisebb fájl, 1 = legjobb minőség
    var level: Double = 0.5 {
        didSet {
            guard oldValue != level, !isApplyingSearchResult else { return }
            targetNote = nil
            scheduleCompression()
        }
    }

    private var job: Task<Void, Never>?
    private var generation = 0
    private var isApplyingSearchResult = false
    /// Az éppen megjelenített eredményfájl. Csak akkor töröljük, ha már nem látszik.
    private var shownResultURL: URL?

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
        inputURL = url
        originalSize = PDFCompressor.fileSize(url) ?? 0
        let document = PDFDocument(url: url)
        pageCount = document?.pageCount ?? 0
        preview = document
        discardShownResult()
        targetNote = nil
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
        let level = level

        job = Task { [weak self] in
            if !immediately {
                // Rövid várakozás, hogy a csúszka húzása közben ne fusson le minden lépésre.
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            }

            let outcome: Result<CompressionResult, Error>
            do {
                outcome = .success(try await Self.compressInBackground(input: inputURL, level: level))
            } catch {
                outcome = .failure(error)
            }

            guard let self, self.isCurrent(jobGeneration) else {
                if case .success(let stale) = outcome { Self.remove(stale.url) }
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
        let target = Int64(megabytes * 1_000_000)
        let jobGeneration = startJob()
        targetNote = nil

        job = Task { [weak self] in
            await self?.searchLevel(input: inputURL, target: target, jobGeneration: jobGeneration)
        }
    }

    private func searchLevel(input: URL, target: Int64, jobGeneration: Int) async {
        var tried: [CompressionResult] = []
        var step = 0

        func attempt(_ level: Double) async -> CompressionResult? {
            step += 1
            progressText = "Célméret keresése… (\(step). lépés)"
            guard let result = try? await Self.compressInBackground(input: input, level: level) else { return nil }
            tried.append(result)
            return result
        }

        var chosen: (level: Double, result: CompressionResult)?
        var reached = false

        // 1. Ha a legjobb minőség is belefér, kész vagyunk.
        if let best = await attempt(1.0), isCurrent(jobGeneration), best.size <= target {
            chosen = (1.0, best)
            reached = true
        }
        // 2. Ha a legkisebb sem fér bele, azt adjuk vissza, jelezve, hogy a cél nem érhető el.
        else if isCurrent(jobGeneration), let smallest = await attempt(0.0) {
            chosen = (0.0, smallest)
            reached = smallest.size <= target

            // 3. Különben felezéses keresés a kettő között.
            if reached {
                var low = 0.0
                var high = 1.0
                for _ in 0..<5 {
                    guard isCurrent(jobGeneration) else { break }
                    let mid = (low + high) / 2
                    guard let candidate = await attempt(mid) else { break }
                    if candidate.size <= target {
                        low = mid
                        chosen = (mid, candidate)
                    } else {
                        high = mid
                    }
                }
            }
        }

        guard isCurrent(jobGeneration) else {
            tried.forEach { Self.remove($0.url) }
            return
        }

        progressText = nil
        for result in tried where result.url != chosen?.result.url {
            Self.remove(result.url)
        }

        guard let chosen else {
            phase = .failed("Nem sikerült tömöríteni a fájlt.")
            return
        }

        isApplyingSearchResult = true
        level = chosen.level
        isApplyingSearchResult = false
        show(chosen.result)
        targetNote = TargetNote(target: target, reached: reached)
    }

    // MARK: - Eredmény kezelése

    private func show(_ result: CompressionResult) {
        let previous = shownResultURL
        phase = .done(result)
        preview = PDFDocument(url: result.url)
        shownResultURL = result.url
        if let previous, previous != result.url { Self.remove(previous) }
    }

    private func discardShownResult() {
        if let shownResultURL { Self.remove(shownResultURL) }
        shownResultURL = nil
    }

    nonisolated private static func compressInBackground(input: URL, level: Double) async throws -> CompressionResult {
        try await Task.detached(priority: .userInitiated) {
            try PDFCompressor.compress(input: input, settings: CompressionSettings(level: level))
        }.value
    }

    nonisolated private static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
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
