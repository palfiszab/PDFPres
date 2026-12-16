import Foundation
import PDFKit
import Quartz

/// A csúszka állásából számolt tömörítési beállítások.
struct CompressionSettings: Equatable, Sendable {
    /// 0 = legkisebb fájl, 1 = legjobb minőség
    var level: Double
    /// Szürkeárnyalatossá alakítás (fekete-fehér)
    var grayscale = false
    /// Metaadatok kezelése
    var metadata: MetadataPolicy = .keep

    /// JPEG minőség (0…1)
    var jpegQuality: Double { 0.10 + 0.80 * level }
    /// A képek leghosszabb oldalának felső korlátja pixelben
    var maxImagePixels: Int { Int((600 + 2900 * level).rounded()) }
    /// A képek arányos kicsinyítése
    var scaleFactor: Double { 0.5 + 0.5 * level }
}

struct CompressionResult: Sendable {
    let url: URL
    let size: Int64
    /// Igaz, ha a linkek, könyvjelzők és űrlapmezők megmaradtak.
    let keepsStructure: Bool
}

enum CompressionError: LocalizedError {
    case cannotOpen
    case locked
    case filterFailed
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .cannotOpen: "A fájl nem nyitható meg PDF-ként."
        case .locked: "Jelszóval védett PDF-et nem tudok tömöríteni."
        case .filterFailed: "Nem sikerült létrehozni a tömörítő szűrőt."
        case .writeFailed: "Nem sikerült kiírni a tömörített PDF-et."
        }
    }
}

enum PDFCompressor {
    /// Tömöríti a PDF-et egy ideiglenes fájlba, és visszaadja az eredményt.
    /// Két módszert használ:
    ///  A) PDFKit újraírás Quartz szűrővel: megtartja a linkeket és könyvjelzőket.
    ///  B) Oldalankénti újrarajzolás Quartz szűrővel: tartalék, ha A nem hoz érdemi csökkenést.
    static func compress(input: URL, settings: CompressionSettings) throws -> CompressionResult {
        guard let document = PDFDocument(url: input) else { throw CompressionError.cannotOpen }
        if document.isLocked { throw CompressionError.locked }

        // Metaadatok: az A) módszer a dokumentumból veszi, a B) a CG környezet adataiból.
        let originalAttributes = document.documentAttributes
        if let newAttributes = MetadataWriter.attributes(for: settings.metadata, original: originalAttributes) {
            document.documentAttributes = newAttributes
        }
        let auxiliaryInfo = MetadataWriter.auxiliaryInfo(from: document.documentAttributes ?? [:])
        guard let filter = makeFilter(settings) else { throw CompressionError.filterFailed }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PDFPres", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let structuredURL = dir.appendingPathComponent("\(id)-a.pdf")
        let redrawnURL = dir.appendingPathComponent("\(id)-b.pdf")

        let originalSize = fileSize(input) ?? .max
        var candidates: [CompressionResult] = []

        // Színátalakító (szürkeárnyalatos) szűrővel a PDFKit kiírása összeomolhat,
        // ezért akkor csak az oldalankénti újrarajzolást használjuk.
        if !settings.grayscale,
           writeKeepingStructure(document, to: structuredURL, filter: filter),
           let size = fileSize(structuredURL) {
            candidates.append(CompressionResult(url: structuredURL, size: size, keepsStructure: true))
        }

        let firstIsGood = candidates.first.map { Double($0.size) < Double(originalSize) * 0.9 } ?? false
        if !firstIsGood,
           redraw(input, to: redrawnURL, filter: filter, info: auxiliaryInfo),
           let size = fileSize(redrawnURL) {
            candidates.append(CompressionResult(url: redrawnURL, size: size, keepsStructure: false))
        }

        guard let smallest = candidates.min(by: { $0.size < $1.size }) else {
            throw CompressionError.writeFailed
        }

        // Ha a szerkezetet megtartó változat legfeljebb 5%-kal nagyobb, azt választjuk.
        let chosen: CompressionResult
        if let structured = candidates.first(where: \.keepsStructure),
           Double(structured.size) <= Double(smallest.size) * 1.05 {
            chosen = structured
        } else {
            chosen = smallest
        }

        for candidate in candidates where candidate.url != chosen.url {
            try? FileManager.default.removeItem(at: candidate.url)
        }
        return chosen
    }

    // MARK: - Quartz szűrő

    /// Ugyanolyan szerkezetű szűrő, mint a macOS beépített „Reduce File Size” szűrője,
    /// csak a csúszkából számolt értékekkel.
    static func makeFilter(_ settings: CompressionSettings) -> QuartzFilter? {
        let properties: [String: Any] = [
            "Domains": ["Applications": true, "Printing": true],
            "FilterType": 1,
            "Name": "PDF Prés",
            "FilterData": [
                "ColorSettings": [
                    "ImageSettings": [
                        "Compression Quality": settings.jpegQuality,
                        "ImageCompression": "ImageJPEGCompress",
                        "ImageScaleSettings": [
                            "ImageScaleFactor": settings.scaleFactor,
                            "ImageScaleInterpolate": true,
                            "ImageSizeMax": settings.maxImagePixels,
                            "ImageSizeMin": 128,
                        ],
                    ],
                ],
            ],
        ]
        if settings.grayscale {
            return makeGrayFilter(imageProperties: properties)
        }
        return QuartzFilter(properties: properties) as QuartzFilter?
    }

    // MARK: - Szürkeárnyalat

    /// A macOS beépített „Gray Tone” szűrője.
    private static let grayToneURL = URL(fileURLWithPath: "/System/Library/Filters/Gray Tone.qfilter")

    /// Elérhető-e a szürkeárnyalatos szűrő ezen a gépen.
    static var isGrayscaleAvailable: Bool {
        FileManager.default.fileExists(atPath: grayToneURL.path)
    }

    /// A beépített Gray Tone szűrőfájlt sima adatként olvassuk be, hozzáfésüljük a
    /// képbeállításainkat, és az eredményt ideiglenes szűrőfájlból töltjük be.
    private static func makeGrayFilter(imageProperties: [String: Any]) -> QuartzFilter? {
        guard let data = try? Data(contentsOf: grayToneURL),
              let grayProperties = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }

        var merged = merge(grayProperties, imageProperties)
        merged["Name"] = "PDF Prés (szürke)"

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PDFPres", isDirectory: true)
        let filterURL = dir.appendingPathComponent(UUID().uuidString + ".qfilter")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let output = try PropertyListSerialization.data(fromPropertyList: merged, format: .xml, options: 0)
            try output.write(to: filterURL)
        } catch {
            return nil
        }
        // A fájl az ideiglenes mappában marad; kilépéskor törlődik.
        return QuartzFilter(url: filterURL) as QuartzFilter?
    }

    /// Mély összefésülés: a beágyazott szótárakat kulcsonként egyesíti, egyébként az overlay nyer.
    private static func merge(_ base: [String: Any], _ overlay: [String: Any]) -> [String: Any] {
        var result = base
        for (key, value) in overlay {
            if let overlayDict = value as? [String: Any], let baseDict = result[key] as? [String: Any] {
                result[key] = merge(baseDict, overlayDict)
            } else {
                result[key] = value
            }
        }
        return result
    }

    // MARK: - A) PDFKit újraírás

    private static func writeKeepingStructure(_ document: PDFDocument, to url: URL, filter: QuartzFilter) -> Bool {
        let options: [PDFDocumentWriteOption: Any] = [
            PDFDocumentWriteOption(rawValue: "QuartzFilter"): filter,
        ]
        return document.write(to: url, withOptions: options)
    }

    // MARK: - B) Oldalankénti újrarajzolás

    private static func redraw(_ input: URL, to output: URL, filter: QuartzFilter, info: [CFString: Any]) -> Bool {
        guard let source = CGPDFDocument(input as CFURL),
              source.numberOfPages > 0,
              let context = CGContext(output as CFURL, mediaBox: nil, info as CFDictionary)
        else { return false }

        guard filter.apply(to: context) else {
            context.closePDF()
            return false
        }

        for index in 1...source.numberOfPages {
            guard let page = source.page(at: index) else { continue }
            let crop = page.getBoxRect(.cropBox)
            let isSideways = page.rotationAngle % 180 != 0
            var box = CGRect(
                x: 0, y: 0,
                width: isSideways ? crop.height : crop.width,
                height: isSideways ? crop.width : crop.height
            )
            context.beginPage(mediaBox: &box)
            context.concatenate(page.getDrawingTransform(.cropBox, rect: box, rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(page)
            context.endPage()
        }

        filter.remove(from: context)
        context.closePDF()
        return true
    }

    // MARK: - Segéd

    /// A tömörítést háttérszálon futtatja.
    static func compressInBackground(input: URL, settings: CompressionSettings) async throws -> CompressionResult {
        try await Task.detached(priority: .userInitiated) {
            try compress(input: input, settings: settings)
        }.value
    }

    /// Ideiglenes eredményfájl törlése.
    static func removeTemporary(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    static func fileSize(_ url: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }
}
