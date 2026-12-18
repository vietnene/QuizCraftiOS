import Foundation
import UIKit

/// Extracts paragraphs, formatting signals (bold, underline, color, highlight), and embedded images from .docx files.
final class DOCXExtractor {
    static func extract(from url: URL) throws -> ExtractedDocument {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw DocumentExtractionError.unreadableFile
        }

        let zip = try MiniZipReader(data: data)

        guard let docXMLData = zip.extractData(for: "word/document.xml") else {
            throw DocumentExtractionError.missingDocumentXML
        }

        // Parse relationships for image rId -> target path
        var relationships: [String: String] = [:]
        if let relsData = zip.extractData(for: "word/_rels/document.xml.rels") {
            let relsParser = RelsXMLDelegate()
            let xp = XMLParser(data: relsData)
            xp.delegate = relsParser
            xp.parse()
            relationships = relsParser.rels
        }

        // Parse document.xml
        let docDelegate = DocumentXMLDelegate(zip: zip, relationships: relationships)
        let xmlParser = XMLParser(data: docXMLData)
        xmlParser.delegate = docDelegate
        xmlParser.parse()

        let title = url.deletingPathExtension().lastPathComponent
        return ExtractedDocument(
            title: title,
            sourceFilename: url.lastPathComponent,
            sourceType: "DOCX",
            lines: docDelegate.lines,
            warnings: docDelegate.warnings
        )
    }
}

private final class RelsXMLDelegate: NSObject, XMLParserDelegate {
    var rels: [String: String] = [:]

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "Relationship" || elementName.hasSuffix(":Relationship") {
            if let id = attributeDict["Id"], let target = attributeDict["Target"] {
                rels[id] = target
            }
        }
    }
}

private final class DocumentXMLDelegate: NSObject, XMLParserDelegate {
    private let zip: MiniZipReader
    private let relationships: [String: String]
    private var savedImageByRelId: [String: String] = [:]

    var lines: [ExtractedLine] = []
    var warnings: [String] = []

    // Table & AlternateContent fallback depth
    private var tableDepth = 0
    private var fallbackDepth = 0

    // Paragraph state
    private var inParagraph = false
    private var currentText = ""
    private var totalChars = 0
    private var boldChars = 0
    private var underlineChars = 0
    private var colorChars = 0
    private var highlightChars = 0
    private var leadingBold = false
    private var leadingUnderline = false
    private var leadingColored = false
    private var recordedLeadingToken = false
    private var currentImages: [String] = []

    // Run state
    private var inRun = false
    private var inRunProperties = false
    private var inTextElement = false
    private var runBold = false
    private var runUnderline = false
    private var runColored = false
    private var runHighlighted = false
    private var runBuffer = ""

    private static let neutralHexColors: Set<String> = [
        "AUTO", "000000", "FFFFFF", "111111", "222222", "333333",
        "444444", "1A1A1A", "262626", "212121", "0D0D0D"
    ]

    init(zip: MiniZipReader, relationships: [String: String]) {
        self.zip = zip
        self.relationships = relationships
    }

    private func localName(_ name: String) -> String {
        if let idx = name.lastIndex(of: ":") {
            return String(name[name.index(after: idx)...])
        }
        return name
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let local = localName(elementName)

        // Bỏ qua <mc:Fallback> để tránh nhân đôi nội dung từ Word AlternateContent
        if local == "Fallback" {
            fallbackDepth += 1
            return
        }
        guard fallbackDepth == 0 else { return }

        switch local {
        case "tbl":
            tableDepth += 1

        case "p":
            inParagraph = true
            resetParagraphState()

        case "r":
            if inParagraph {
                inRun = true
                runBold = false
                runUnderline = false
                runColored = false
                runHighlighted = false
                runBuffer = ""
            }

        case "rPr":
            if inRun {
                inRunProperties = true
            }

        case "b", "bCs":
            if inRunProperties {
                let val = (attributeDict["w:val"] ?? attributeDict["val"] ?? "true").lowercased()
                if val != "0" && val != "false" {
                    runBold = true
                }
            }

        case "u":
            if inRunProperties {
                let val = (attributeDict["w:val"] ?? attributeDict["val"] ?? "single").lowercased()
                if val != "none" && val != "0" && val != "false" {
                    runUnderline = true
                }
            }

        case "color":
            if inRunProperties {
                let val = (attributeDict["w:val"] ?? attributeDict["val"] ?? "auto").uppercased()
                if !val.isEmpty && !Self.neutralHexColors.contains(val) {
                    runColored = true
                }
            }

        case "highlight":
            if inRunProperties {
                let val = (attributeDict["w:val"] ?? attributeDict["val"] ?? "none").lowercased()
                if val != "none" && val != "white" {
                    runHighlighted = true
                }
            }

        case "shd":
            if inRunProperties {
                let fill = (attributeDict["w:fill"] ?? attributeDict["fill"] ?? "auto").uppercased()
                if !fill.isEmpty && fill != "AUTO" && fill != "FFFFFF" && fill != "NONE" && fill != "F8F9FA" {
                    runHighlighted = true
                }
            }

        case "t", "instrText":
            if inRun && local == "t" {
                inTextElement = true
                runBuffer = ""
            }

        case "tab":
            if inRun {
                appendRunText("   ")
            }

        case "br", "cr":
            if inParagraph {
                flushCurrentParagraph(keepImages: false)
            }

        case "blip":
            if let rId = attributeDict["r:embed"] ?? attributeDict["embed"] ?? attributeDict["r:link"] {
                attachImage(relId: rId)
            }

        case "imagedata":
            if let rId = attributeDict["r:id"] ?? attributeDict["id"] ?? attributeDict["o:relid"] {
                attachImage(relId: rId)
            }

        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if fallbackDepth == 0 && inTextElement {
            runBuffer.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = localName(elementName)

        if local == "Fallback" {
            fallbackDepth = max(0, fallbackDepth - 1)
            return
        }
        guard fallbackDepth == 0 else { return }

        switch local {
        case "tbl":
            tableDepth = max(0, tableDepth - 1)

        case "t":
            if inTextElement {
                appendRunText(runBuffer)
                runBuffer = ""
                inTextElement = false
            }

        case "rPr":
            inRunProperties = false

        case "r":
            inRun = false
            inRunProperties = false
            inTextElement = false

        case "p":
            if inParagraph {
                flushCurrentParagraph(keepImages: false)
                inParagraph = false
            }

        default:
            break
        }
    }

    private func appendRunText(_ text: String) {
        guard !text.isEmpty else { return }
        // Chuẩn hóa khoảng trắng đặc biệt (NBSP \u{00A0}, thin space, v.v.) về dấu cách ASCII
        let normalized = Self.normalizeUnicodeSpaces(text)
        currentText.append(normalized)
        let nonWSCount = normalized.filter { !$0.isWhitespace }.count
        if nonWSCount > 0 {
            if !recordedLeadingToken {
                recordedLeadingToken = true
                leadingBold = runBold
                leadingUnderline = runUnderline
                leadingColored = runColored || runHighlighted
            }
            totalChars += nonWSCount
            if runBold { boldChars += nonWSCount }
            if runUnderline { underlineChars += nonWSCount }
            if runColored { colorChars += nonWSCount }
            if runHighlighted { highlightChars += nonWSCount }
        }
    }

    /// Chuyển các ký tự khoảng trắng Unicode đặc biệt (đặc biệt là NBSP \u{00A0} trong Word)
    /// thành dấu cách thường " " để các biểu thức chính quy \s hoạt động chính xác 100%.
    /// Lưu ý: KHÔNG xóa \u{00AD} ở đây vì font TCVN3 dùng \u{00AD} cho chữ "ư".
    private static func normalizeUnicodeSpaces(_ input: String) -> String {
        var out = ""
        out.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0x00A0, 0x1680, 0x2000...0x200A, 0x202F, 0x205F, 0x3000:
                out.append(" ")
            case 0x200B, 0x200C, 0x200D, 0xFEFF:
                continue
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    private func attachImage(relId: String) {
        if let existing = savedImageByRelId[relId] {
            if !currentImages.contains(existing) {
                currentImages.append(existing)
            }
            return
        }
        guard var target = relationships[relId] else { return }
        while target.hasPrefix("../") {
            target = String(target.dropFirst(3))
        }
        let zipPath = target.hasPrefix("word/") ? target : "word/\(target)"
        guard let imgData = zip.extractData(for: zipPath) else { return }

        // Ensure image is renderable by iOS UIImage (converts if valid; skips EMF/WMF if unsupported)
        guard let uiImage = UIImage(data: imgData) else {
            warnings.append("Bỏ qua 1 hình ảnh không tương thích iOS (\(zipPath)).")
            return
        }

        let ext = (zipPath as NSString).pathExtension.lowercased()
        let dataToSave: Data
        let saveExt: String
        if ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "gif" || ext == "webp" {
            dataToSave = imgData
            saveExt = ext == "jpeg" ? "jpg" : ext
        } else if let png = uiImage.pngData() {
            dataToSave = png
            saveExt = "png"
        } else {
            return
        }

        if let saved = QuizStorage.saveImageDataToDisk(dataToSave, preferredExtension: saveExt) {
            savedImageByRelId[relId] = saved
            currentImages.append(saved)
        }
    }

    private func resetParagraphState() {
        currentText = ""
        totalChars = 0
        boldChars = 0
        underlineChars = 0
        colorChars = 0
        highlightChars = 0
        leadingBold = false
        leadingUnderline = false
        leadingColored = false
        recordedLeadingToken = false
        currentImages = []
    }

    private func flushCurrentParagraph(keepImages: Bool) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty || !currentImages.isEmpty {
            let denom = Double(max(1, totalChars))
            let line = ExtractedLine(
                text: trimmed,
                boldRatio: Double(boldChars) / denom,
                underlineRatio: Double(underlineChars) / denom,
                colorRatio: Double(colorChars) / denom,
                highlightRatio: Double(highlightChars) / denom,
                leadingBold: leadingBold,
                leadingUnderline: leadingUnderline,
                leadingColored: leadingColored,
                imageFilenames: currentImages,
                isInTable: tableDepth > 0
            )
            lines.append(line)
        }
        let savedImages = keepImages ? currentImages : []
        resetParagraphState()
        currentImages = savedImages
    }
}
