import Foundation
import PDFKit

/// A PDF szöveges metaadatai. `nil` mező: az eredeti érték marad, üres szöveg: törlődik.
struct PDFMetadata: Equatable, Sendable {
    var title: String?
    var author: String?
    var subject: String?
    /// Vesszővel elválasztva
    var keywords: String?

    /// Az eredeti dokumentum értékei, kitöltött mezőkkel (szerkesztéshez).
    static func from(_ attributes: [AnyHashable: Any]?) -> PDFMetadata {
        let attributes = attributes ?? [:]
        func text(_ key: PDFDocumentAttribute) -> String {
            attributes[key] as? String ?? ""
        }
        let keywords: String
        if let list = attributes[PDFDocumentAttribute.keywordsAttribute] as? [String] {
            keywords = list.joined(separator: ", ")
        } else {
            keywords = attributes[PDFDocumentAttribute.keywordsAttribute] as? String ?? ""
        }
        return PDFMetadata(
            title: text(.titleAttribute),
            author: text(.authorAttribute),
            subject: text(.subjectAttribute),
            keywords: keywords
        )
    }
}

/// Mi legyen a metaadatokkal.
enum MetadataPolicy: Equatable, Sendable {
    case keep
    case remove
    case replace(PDFMetadata)
}

/// A felületen választható lehetőségek.
enum MetadataKind: String, CaseIterable, Identifiable {
    case keep = "Megtartás"
    case remove = "Törlés"
    case replace = "Átírás"
    var id: Self { self }
}

enum MetadataWriter {
    /// Az új dokumentum-attribútumok; `nil`, ha minden marad a régiben.
    static func attributes(for policy: MetadataPolicy, original: [AnyHashable: Any]?) -> [AnyHashable: Any]? {
        switch policy {
        case .keep:
            return nil
        case .remove:
            return [:]
        case .replace(let metadata):
            var attributes = original ?? [:]
            set(&attributes, .titleAttribute, metadata.title)
            set(&attributes, .authorAttribute, metadata.author)
            set(&attributes, .subjectAttribute, metadata.subject)
            if let keywords = metadata.keywords {
                let list = keywords
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                if list.isEmpty {
                    attributes.removeValue(forKey: PDFDocumentAttribute.keywordsAttribute)
                } else {
                    attributes[PDFDocumentAttribute.keywordsAttribute] = list
                }
            }
            return attributes
        }
    }

    private static func set(_ attributes: inout [AnyHashable: Any], _ key: PDFDocumentAttribute, _ value: String?) {
        guard let value else { return }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            attributes.removeValue(forKey: key)
        } else {
            attributes[key] = trimmed
        }
    }

    /// Ugyanez Core Graphics PDF-környezethez (oldalankénti újrarajzolás).
    static func auxiliaryInfo(from attributes: [AnyHashable: Any]) -> [CFString: Any] {
        var info: [CFString: Any] = [:]
        let mapping: [(PDFDocumentAttribute, CFString)] = [
            (.titleAttribute, kCGPDFContextTitle),
            (.authorAttribute, kCGPDFContextAuthor),
            (.subjectAttribute, kCGPDFContextSubject),
            (.creatorAttribute, kCGPDFContextCreator),
        ]
        for (key, cgKey) in mapping {
            if let value = attributes[key] as? String, !value.isEmpty {
                info[cgKey] = value
            }
        }
        if let list = attributes[PDFDocumentAttribute.keywordsAttribute] as? [String], !list.isEmpty {
            info[kCGPDFContextKeywords] = list
        } else if let text = attributes[PDFDocumentAttribute.keywordsAttribute] as? String, !text.isEmpty {
            info[kCGPDFContextKeywords] = text
        }
        return info
    }
}
