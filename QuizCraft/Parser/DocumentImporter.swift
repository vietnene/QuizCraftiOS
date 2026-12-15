import Foundation

/// High-level coordinator that opens a security-scoped URL (.docx, .pdf, .txt),
/// extracts styled lines + embedded images, and normalizes them into a QuizDeck.
enum DocumentImporter {
    static func importFile(from url: URL) async throws -> QuizDeck {
        try await Task.detached(priority: .userInitiated) {
            let needsStop = url.startAccessingSecurityScopedResource()
            defer {
                if needsStop {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let ext = url.pathExtension.lowercased()
            let extracted: ExtractedDocument

            switch ext {
            case "docx":
                extracted = try DOCXExtractor.extract(from: url)
            case "pdf":
                extracted = try PDFExtractor.extract(from: url)
            case "txt", "md":
                let raw = try String(contentsOf: url, encoding: .utf8)
                let lines = raw.components(separatedBy: .newlines).map { ExtractedLine(text: $0) }
                extracted = ExtractedDocument(
                    title: url.deletingPathExtension().lastPathComponent,
                    sourceFilename: url.lastPathComponent,
                    sourceType: "TXT",
                    lines: lines
                )
            default:
                throw DocumentExtractionError.unsupportedFormat(ext)
            }

            return QuizNormalizer.normalize(document: extracted)
        }.value
    }
}
