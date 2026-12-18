import Foundation

struct ExtractedLine {
    var text: String
    var boldRatio: Double = 0.0
    var underlineRatio: Double = 0.0
    var colorRatio: Double = 0.0
    var highlightRatio: Double = 0.0
    var leadingBold: Bool = false
    var leadingUnderline: Bool = false
    var leadingColored: Bool = false
    var imageFilenames: [String] = []
    var isInTable: Bool = false

    var isSignificantlyBold: Bool { boldRatio >= 0.45 }
    var isSignificantlyUnderlined: Bool { underlineRatio >= 0.35 }
    var hasDistinctColorOrHighlight: Bool { colorRatio >= 0.25 || highlightRatio >= 0.20 }
}

struct ExtractedDocument {
    var title: String
    var sourceFilename: String
    var sourceType: String
    var lines: [ExtractedLine]
    var warnings: [String] = []
}

enum DocumentExtractionError: LocalizedError {
    case unreadableFile
    case invalidArchive
    case missingDocumentXML
    case invalidPDF
    case unsupportedFormat(String)

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "Không thể đọc tệp tin. Vui lòng kiểm tra quyền truy cập tệp."
        case .invalidArchive:
            return "Tệp Word (.docx) bị hỏng hoặc không đúng định dạng nén chuẩn."
        case .missingDocumentXML:
            return "Không tìm thấy nội dung word/document.xml trong tệp Word."
        case .invalidPDF:
            return "Không thể mở tệp PDF. Tệp có thể bị lỗi hoặc được bảo vệ bằng mật khẩu."
        case .unsupportedFormat(let ext):
            return "Định dạng .\(ext) chưa được hỗ trợ. Vui lòng chọn tệp .docx, .pdf hoặc .txt."
        }
    }
}
