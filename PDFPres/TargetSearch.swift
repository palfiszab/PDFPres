import Foundation

struct TargetSearchOutcome: Sendable {
    let level: Double
    let result: CompressionResult
    /// Igaz, ha az eredmény belefér a célméretbe.
    let reached: Bool
}

/// Megkeresi a legjobb minőséget, amellyel a PDF még belefér a megadott méretbe.
enum TargetSearch {
    /// Legfeljebb ennyi tömörítést futtat egy fájlra.
    static let maxSteps = 7

    static func run(
        input: URL,
        target: Int64,
        settings baseSettings: CompressionSettings,
        onStep: @MainActor (Int) -> Void = { _ in }
    ) async throws -> TargetSearchOutcome {
        var tried: [CompressionResult] = []
        var step = 0

        func attempt(_ level: Double) async throws -> CompressionResult {
            try Task.checkCancellation()
            step += 1
            await onStep(step)
            var settings = baseSettings
            settings.level = level
            let result = try await PDFCompressor.compressInBackground(input: input, settings: settings)
            tried.append(result)
            try Task.checkCancellation()
            return result
        }

        do {
            var chosen: (level: Double, result: CompressionResult)
            var reached: Bool

            // 1. Ha a legjobb minőség is belefér, kész vagyunk.
            let best = try await attempt(1.0)
            if best.size <= target {
                chosen = (1.0, best)
                reached = true
            } else {
                // 2. Ha a legkisebb sem fér bele, azt adjuk vissza, jelezve, hogy a cél nem érhető el.
                let smallest = try await attempt(0.0)
                chosen = (0.0, smallest)
                reached = smallest.size <= target

                // 3. Különben felezéses keresés a kettő között.
                if reached {
                    var low = 0.0
                    var high = 1.0
                    for _ in 0..<(maxSteps - 2) {
                        let mid = (low + high) / 2
                        let candidate = try await attempt(mid)
                        if candidate.size <= target {
                            low = mid
                            chosen = (mid, candidate)
                        } else {
                            high = mid
                        }
                    }
                }
            }

            for result in tried where result.url != chosen.result.url {
                PDFCompressor.removeTemporary(result.url)
            }
            return TargetSearchOutcome(level: chosen.level, result: chosen.result, reached: reached)
        } catch {
            tried.forEach { PDFCompressor.removeTemporary($0.url) }
            throw error
        }
    }
}
