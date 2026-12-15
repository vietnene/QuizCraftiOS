import Foundation
import PDFKit
import UIKit

/// Extracts styled lines (bold/underline/color) AND embedded images (positioned accurately by Y coordinate) from PDF files.
final class PDFExtractor {
    static func extract(from url: URL) throws -> ExtractedDocument {
        guard let pdfDoc = PDFDocument(url: url) else {
            throw DocumentExtractionError.invalidPDF
        }

        var allLines: [ExtractedLine] = []
        var warnings: [String] = []
        let pageCount = pdfDoc.pageCount

        if pageCount == 0 {
            throw DocumentExtractionError.invalidPDF
        }

        for pageIndex in 0..<pageCount {
            guard let page = pdfDoc.page(at: pageIndex) else { continue }
            let pageLines = extractPage(page: page, pageIndex: pageIndex)
            allLines.append(contentsOf: pageLines)
        }

        if allLines.isEmpty {
            warnings.append("PDF không có lớp văn bản (có thể là PDF dạng ảnh scan). Ứng dụng hiện hỗ trợ tốt nhất PDF có văn bản và hình ảnh nhúng.")
        }

        let title = url.deletingPathExtension().lastPathComponent
        return ExtractedDocument(
            title: title,
            sourceFilename: url.lastPathComponent,
            sourceType: "PDF",
            lines: allLines,
            warnings: warnings
        )
    }

    private struct PositionedItem {
        let topY: CGFloat // PDF coordinates: larger Y = higher on page
        let order: Int
        let line: ExtractedLine
    }

    private static func extractPage(page: PDFPage, pageIndex: Int) -> [ExtractedLine] {
        var positioned: [PositionedItem] = []
        var orderCounter = 0

        // 1. Extract text lines with styling and Y coordinates
        if let attrStr = page.attributedString, attrStr.length > 0 {
            let fullString = attrStr.string as NSString
            var cursor = 0
            let length = fullString.length

            while cursor < length {
                let lineRange = fullString.lineRange(for: NSRange(location: cursor, length: 0))
                let rawLine = fullString.substring(with: lineRange)
                let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)

                if !trimmed.isEmpty {
                    let styleStats = computeStyleStats(in: attrStr, range: lineRange)
                    let topY: CGFloat
                    if let sel = page.selection(for: lineRange) {
                        let bounds = sel.bounds(for: page)
                        topY = bounds.isEmpty ? CGFloat(10000 - orderCounter) : bounds.maxY
                    } else {
                        topY = CGFloat(10000 - orderCounter)
                    }

                    let line = ExtractedLine(
                        text: trimmed,
                        boldRatio: styleStats.boldRatio,
                        underlineRatio: styleStats.underlineRatio,
                        colorRatio: styleStats.colorRatio,
                        highlightRatio: styleStats.highlightRatio,
                        imageFilenames: [],
                        isInTable: false
                    )
                    positioned.append(PositionedItem(topY: topY, order: orderCounter, line: line))
                    orderCounter += 1
                }

                cursor = NSMaxRange(lineRange)
            }
        } else if let plain = page.string, !plain.isEmpty {
            let rawLines = plain.components(separatedBy: .newlines)
            for raw in rawLines {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    positioned.append(PositionedItem(
                        topY: CGFloat(10000 - orderCounter),
                        order: orderCounter,
                        line: ExtractedLine(text: trimmed)
                    ))
                    orderCounter += 1
                }
            }
        }

        // 2. Detect embedded image regions using CGPDFScanner and render them cleanly via PDFPage
        let imageRects = detectImageRects(on: page)
        let mediaBox = page.bounds(for: .mediaBox)
        let pageArea = max(1.0, mediaBox.width * mediaBox.height)

        for rect in imageRects {
            let clamped = rect.intersection(mediaBox)
            guard !clamped.isNull, clamped.width >= 32, clamped.height >= 22 else { continue }
            let areaRatio = (clamped.width * clamped.height) / pageArea
            // Skip tiny decorative icons and full-page background/scan sheets
            if areaRatio > 0.90 { continue }

            if let rendered = renderRegion(clamped, from: page),
               let jpgData = rendered.jpegData(compressionQuality: 0.88),
               let savedName = QuizStorage.saveImageDataToDisk(jpgData, preferredExtension: "jpg") {
                positioned.append(PositionedItem(
                    topY: clamped.maxY,
                    order: orderCounter,
                    line: ExtractedLine(text: "", imageFilenames: [savedName])
                ))
                orderCounter += 1
            }
        }

        // Sort top-to-bottom (descending Y in PDF coordinate space)
        positioned.sort { lhs, rhs in
            if abs(lhs.topY - rhs.topY) > 4.0 {
                return lhs.topY > rhs.topY
            }
            return lhs.order < rhs.order
        }

        return positioned.map { $0.line }
    }

    private struct StyleStats {
        let boldRatio: Double
        let underlineRatio: Double
        let colorRatio: Double
        let highlightRatio: Double
    }

    private static func computeStyleStats(in attrStr: NSAttributedString, range: NSRange) -> StyleStats {
        var total = 0
        var bold = 0
        var underline = 0
        var colored = 0
        var highlighted = 0

        let nsText = attrStr.string as NSString
        attrStr.enumerateAttributes(in: range, options: []) { attrs, subRange, _ in
            let sub = nsText.substring(with: subRange)
            let count = sub.filter { !$0.isWhitespace }.count
            guard count > 0 else { return }
            total += count

            if let font = attrs[.font] as? UIFont {
                let traits = font.fontDescriptor.symbolicTraits
                let name = font.fontName.lowercased()
                if traits.contains(.traitBold) || name.contains("bold") || name.contains("heavy") || name.contains("semibold") {
                    bold += count
                }
            }

            if let uStyle = attrs[.underlineStyle] as? Int, uStyle != 0 {
                underline += count
            }

            if let fg = attrs[.foregroundColor] as? UIColor, isDistinctColor(fg) {
                colored += count
            }

            if let bg = attrs[.backgroundColor] as? UIColor, isDistinctBackground(bg) {
                highlighted += count
            }
        }

        let denom = Double(max(1, total))
        return StyleStats(
            boldRatio: Double(bold) / denom,
            underlineRatio: Double(underline) / denom,
            colorRatio: Double(colored) / denom,
            highlightRatio: Double(highlighted) / denom
        )
    }

    private static func isDistinctColor(_ color: UIColor) -> Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return false }
        if a < 0.2 { return false }
        // Near black / dark gray / white are NOT distinct answer colors
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let saturation = maxC - minC
        return saturation > 0.22
    }

    private static func isDistinctBackground(_ color: UIColor) -> Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return false }
        if a < 0.2 { return false }
        // Ignore pure white or near-white background
        if r > 0.94 && g > 0.94 && b > 0.94 { return false }
        return true
    }

    private static func renderRegion(_ rect: CGRect, from page: PDFPage) -> UIImage? {
        let scale: CGFloat = 2.0
        let targetSize = CGSize(width: rect.width * scale, height: rect.height * scale)
        guard targetSize.width > 10, targetSize.height > 10, targetSize.width < 4000, targetSize.height < 4000 else {
            return nil
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext
            UIColor.white.setFill()
            cg.fill(CGRect(origin: .zero, size: targetSize))

            // Flip Y to PDF coordinate space and translate to crop rect
            cg.translateBy(x: 0, y: targetSize.height)
            cg.scaleBy(x: scale, y: -scale)
            cg.translateBy(x: -rect.origin.x, y: -rect.origin.y)
            page.draw(with: .mediaBox, to: cg)
        }
    }

    private static func detectImageRects(on page: PDFPage) -> [CGRect] {
        guard let cgPage = page.pageRef else { return [] }
        guard let pageDict = cgPage.dictionary else { return [] }

        let collector = PDFImageRectCollector(pageDict: pageDict)
        guard let table = CGPDFOperatorTableCreate() else { return [] }
        defer { CGPDFOperatorTableRelease(table) }

        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            guard let info = info else { return }
            let c = Unmanaged<PDFImageRectCollector>.fromOpaque(info).takeUnretainedValue()
            c.pushState()
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            guard let info = info else { return }
            let c = Unmanaged<PDFImageRectCollector>.fromOpaque(info).takeUnretainedValue()
            c.popState()
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            guard let info = info else { return }
            var f: CGPDFReal = 0, e: CGPDFReal = 0, d: CGPDFReal = 0, cVal: CGPDFReal = 0, b: CGPDFReal = 0, a: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &f),
                  CGPDFScannerPopNumber(scanner, &e),
                  CGPDFScannerPopNumber(scanner, &d),
                  CGPDFScannerPopNumber(scanner, &cVal),
                  CGPDFScannerPopNumber(scanner, &b),
                  CGPDFScannerPopNumber(scanner, &a) else { return }
            let m = CGAffineTransform(a: a, b: b, c: cVal, d: d, tx: e, ty: f)
            let collector = Unmanaged<PDFImageRectCollector>.fromOpaque(info).takeUnretainedValue()
            collector.concat(m)
        }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
            guard let info = info else { return }
            var namePtr: UnsafePointer<Int8>? = nil
            guard CGPDFScannerPopName(scanner, &namePtr), let namePtr = namePtr else { return }
            let collector = Unmanaged<PDFImageRectCollector>.fromOpaque(info).takeUnretainedValue()
            collector.handleDo(xObjectName: namePtr)
        }

        let contentStream = CGPDFContentStreamCreateWithPage(cgPage)
        let infoPtr = Unmanaged.passUnretained(collector).toOpaque()
        let scanner = CGPDFScannerCreate(contentStream, table, infoPtr)
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
        CGPDFContentStreamRelease(contentStream)

        // Deduplicate overlapping image rects
        var unique: [CGRect] = []
        for r in collector.imageRects {
            if !unique.contains(where: { existing in
                let inter = existing.intersection(r)
                let minArea = min(existing.width * existing.height, r.width * r.height)
                return !inter.isNull && (inter.width * inter.height) > minArea * 0.85
            }) {
                unique.append(r)
            }
        }
        return unique
    }
}

private final class PDFImageRectCollector {
    let pageDict: CGPDFDictionaryRef
    var ctmStack: [CGAffineTransform] = [.identity]
    var imageRects: [CGRect] = []

    init(pageDict: CGPDFDictionaryRef) {
        self.pageDict = pageDict
    }

    var currentCTM: CGAffineTransform {
        get { ctmStack.last ?? .identity }
        set {
            if ctmStack.isEmpty {
                ctmStack.append(newValue)
            } else {
                ctmStack[ctmStack.count - 1] = newValue
            }
        }
    }

    func pushState() {
        ctmStack.append(currentCTM)
    }

    func popState() {
        if ctmStack.count > 1 {
            ctmStack.removeLast()
        }
    }

    func concat(_ matrix: CGAffineTransform) {
        currentCTM = matrix.concatenating(currentCTM)
    }

    func handleDo(xObjectName: UnsafePointer<Int8>) {
        var resources: CGPDFDictionaryRef? = nil
        guard CGPDFDictionaryGetDictionary(pageDict, "Resources", &resources), let res = resources else { return }
        var xObjects: CGPDFDictionaryRef? = nil
        guard CGPDFDictionaryGetDictionary(res, "XObject", &xObjects), let xObjDict = xObjects else { return }
        var stream: CGPDFStreamRef? = nil
        guard CGPDFDictionaryGetStream(xObjDict, xObjectName, &stream), let xStream = stream else { return }
        guard let streamDict = CGPDFStreamGetDictionary(xStream) else { return }

        var subtypePtr: UnsafePointer<Int8>? = nil
        guard CGPDFDictionaryGetName(streamDict, "Subtype", &subtypePtr), let subtypePtr = subtypePtr else { return }
        let subtype = String(cString: subtypePtr)

        if subtype == "Image" {
            let unitRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            let transformed = unitRect.applying(currentCTM).standardized
            if transformed.width >= 30 && transformed.height >= 20 {
                imageRects.append(transformed)
            }
        }
    }
}
