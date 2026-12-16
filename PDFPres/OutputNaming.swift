import Foundation

/// A mentett fájlok elnevezése: „név_T.pdf”.
enum OutputNaming {
    /// „név_T.pdf”; ha foglalt, akkor „név_2_T.pdf”, „név_3_T.pdf” stb., hogy mindig _T-re végződjön.
    /// Alapból az eredeti fájl mappájába mutat.
    static func uniqueURL(for original: URL, in folder: URL? = nil) -> URL {
        let folder = folder ?? original.deletingLastPathComponent()
        let baseName = original.deletingPathExtension().lastPathComponent
        var candidate = folder.appendingPathComponent("\(baseName)_T").appendingPathExtension("pdf")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(baseName)_\(counter)_T").appendingPathExtension("pdf")
            counter += 1
        }
        return candidate
    }
}
