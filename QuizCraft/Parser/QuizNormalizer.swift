import Foundation

/// Normalizes heterogeneous Word/PDF/TXT extracted lines into a single unified QuizDeck format.
/// Supports standard Vietnamese quizzes, bold/color/underline/X/*/[Đáp án] keys,
/// messy VB-style dumps (CAU/HA/TA/DA including corrupted numbering), TCVN3 auto-decoding,
/// unlabeled 4-line options, inline images, and mandatory fallback-to-A reporting.
final class QuizNormalizer {
    private struct DraftOption {
        var text: String
        var imageFilename: String?
        var boldRatio: Double
        var underlineRatio: Double
        var colorRatio: Double
        var highlightRatio: Double
        var leadingBold: Bool
        var leadingUnderline: Bool
        var leadingColored: Bool
        var markerMethod: AnswerDetectionMethod?
    }

    private struct DraftQuestion {
        var displayNumber: Int
        var promptLines: [String] = []
        var extraUnlabeledLines: [ExtractedLine] = []
        var imageFilenames: [String] = []
        var options: [DraftOption] = []
        var explicitAnswerIndex: Int?
        var explanationLines: [String] = []
        var malformedNote: String?
    }

    // Compiled regex helpers
    private static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression {
        return try! NSRegularExpression(pattern: pattern, options: options)
    }

    // 1. VB-style option: DA(82,1) = "...", TA(1, 1) = "...", TA, 1) = "...", CAU(103,3) = "...", DA3,1) = "..."
    private static let vbOptionRegex = regex(
        #"^(?:DA|TA|TB|TC|PA|OPT|CAU|HA)\s*\(?\s*\d*\s*,\s*(\d+)\s*\)?\s*=\s*(.*)$"#,
        options: [.caseInsensitive]
    )
    // 2. Truncated VB option with comma: "0,1) = ...", "9,4) = ..."
    private static let truncatedCommaOptionRegex = regex(
        #"^\d+\s*,\s*(\d+)\s*\)\s*=\s*(.*)$"#
    )
    // 3. Truncated VB option single digit: "1) = ...", "2) = ..."
    private static let truncatedDigitOptionRegex = regex(
        #"^([1-8])\s*\)\s*=\s*(.*)$"#
    )
    // 4. VB-style question (including broken ones like HA) =, HA(9 =, HA(1=, HA=, HA1) =, CAU(9=, CAU(10=):
    private static let vbQuestionRegex = regex(
        #"^(?:CAU|HA|HB|HC|HD|CH|CAUHOI)\s*(?:\(\s*\d*\s*\)?|\d+\)?|\))?\s*=\s*(.*)$"#,
        options: [.caseInsensitive]
    )
    // 5. VB metadata lines: DA(45) = 1, DiemA(45) = 1, (45)
    private static let vbAnswerMetaRegex = regex(
        #"^(?:DA|DapAn|KEY)\s*\(\s*\d+\s*\)\s*=\s*([1-8A-Ha-h])\s*$"#,
        options: [.caseInsensitive]
    )
    private static let vbScoreMetaRegex = regex(
        #"^(?:DiemA|Diem|Point|Score)\s*\(\s*\d*\s*\)\s*=\s*[\d.,]+\s*$"#,
        options: [.caseInsensitive]
    )
    private static let strayParenNumberRegex = regex(#"^\(\s*\d+\s*\)\s*$"#)

    // 6. Standard Vietnamese question header: "Câu 1:", "Câu 79 (1.2đ) :", "Câu A07 (1.0 điểm | Ảnh #01):", "Câu3:"
    private static let cauQuestionRegex = regex(
        #"^(?:Câu|Cau|Question|Bài|Bai)\s*([A-Za-z]?\d+)(?:\s*\([^)]*\))?\s*[:.\-–]?\s*(.*)$"#,
        options: [.caseInsensitive]
    )
    // 7. Numbered question: "1. An toàn máy tính là gì?", "61.Bản rõ là?", "24." Cho biết..."
    private static let numberedQuestionRegex = regex(
        #"^(\d{1,4})\s*[.)]\s*(.+)$"#
    )

    // 8. Standard option A-F with optional leading X / * / checkmark / [X] / (X)
    // Đã hỗ trợ: "X A.", "X   C.", "x. B.", "[X] D.", "*A.", "* B.", "✓ C."
    private static let standardOptionRegex = regex(
        #"^(?:(\*\s*|\[[xX✓✔]\]\s*|\([xX✓✔]\)\s*|[xX✓✔√→>][\.\-–\)]?\s+))?([A-Fa-f])\s*[.):]\s*(.*)$"#
    )

    // 8b. Standalone marker line (ví dụ cột riêng trong bảng Word chỉ chứa mỗi chữ "X" hoặc "*")
    private static let standaloneMarkerRegex = regex(
        #"^(?:(\*)|\[[xX✓✔]\]|\([xX✓✔]\)|[xX✓✔√→>])$"#
    )

    // 9. Explicit answer line: "Đáp án đúng: C. Repeater", "Đáp án: B", "Answer: A", "ĐA: D"
    private static let explicitAnswerRegex = regex(
        #"^(?:Đáp\s*án(?:\s*đúng)?|Dap\s*an(?:\s*dung)?|ĐA|Answer|Key|Trả\s*lời)\s*[:=\-–]\s*([A-Fa-f1-6])(?:\b|[.)\s].*|$)"#,
        options: [.caseInsensitive]
    )

    // 10. Explanation / note line
    private static let explanationRegex = regex(
        #"^(?:Ghi\s*chú|Giải\s*thích|Lời\s*giải|Hướng\s*dẫn|Note)\b\s*(.*)$"#,
        options: [.caseInsensitive]
    )

    // 11. Section header / noise lines to ignore between questions
    private static let sectionHeaderRegex = regex(
        #"^(?:PHẦN\s+[IVX0-9A-Z]+|CHƯƠNG\s+[IVX0-9]+|MỤC\s+[IVX0-9]+|NGÂN\s*HÀNG\s*CÂU\s*HỎI|BẢNG\s*ĐÁP\s*ÁN|ĐÁP\s*ÁN\s*THAM\s*KHẢO|Quy\s*ước\s*đánh\s*dấu)\b"#,
        options: [.caseInsensitive]
    )

    // 12. Bracketed answer marker inside option text: "[Đáp án theo .exe]", "[Đáp án đúng]", "(Đáp án đúng)", "[Đúng]"
    private static let bracketAnswerMarkerRegex = regex(
        #"\s*(?:\[\s*(?:Đáp\s*án[^\]]*|Đúng|Correct)\s*\]|\(\s*(?:Đáp\s*án\s*đúng|Đúng|Correct)\s*\))\s*"#,
        options: [.caseInsensitive]
    )

    // 13. Trailing answer key entry like "1.A", "2-C", "Câu 3: B"
    private static let trailingKeyPairRegex = regex(
        #"(?:Câu\s*)?(\d{1,4})\s*[:.\-–)]\s*([A-Fa-f])(?=\s|$|,|;)"#,
        options: [.caseInsensitive]
    )

    static func normalize(document: ExtractedDocument) -> QuizDeck {
        var warnings = document.warnings
        var tcvn3Count = 0

        // Step 1: Preprocess lines (TCVN3 conversion + normalize Unicode spaces + split inline options)
        var processedLines: [ExtractedLine] = []
        for rawLine in document.lines {
            let (convertedText, didConvert) = TCVN3Converter.convertIfNeeded(rawLine.text)
            if didConvert { tcvn3Count += 1 }

            var cleanLine = rawLine
            // Chuẩn hóa NBSP (\u{00A0}), tab, zero-width space về dấu cách ASCII thường sau khi giải mã TCVN3
            cleanLine.text = normalizeWhitespace(convertedText)

            // Skip summary table rows that clearly don't look like questions, options, or standalone answer markers
            if cleanLine.isInTable && cleanLine.imageFilenames.isEmpty {
                let t = cleanLine.text
                if !looksLikeQuestionOrOption(t) && !matches(standaloneMarkerRegex, in: t) {
                    continue
                }
            }

            let split = splitInlineOptionsIfNeeded(cleanLine)
            processedLines.append(contentsOf: split)
        }

        // Step 2: Check for a trailing answer-key block (e.g., "ĐÁP ÁN" at end of file)
        var trailingKeyMap: [Int: Int] = [:]
        let contentLines = extractTrailingAnswerKey(from: processedLines, keyMap: &trailingKeyMap)

        // Kiểm tra xem tài liệu có dùng tiêu đề dạng "Câu X" hay không để tránh nhận nhầm danh sách 1. 2. trong đề bài
        let usesCauHeaders = contentLines.contains { line in
            matches(cauQuestionRegex, in: line.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // Step 3: State-machine parse into DraftQuestions
        var drafts: [DraftQuestion] = []
        var current: DraftQuestion? = nil
        var autoCounter = 0
        var inExplanation = false
        var pendingMarkerForNextOption: String? = nil

        func flushCurrent() {
            if let q = current {
                drafts.append(q)
            }
            current = nil
            inExplanation = false
            pendingMarkerForNextOption = nil
        }

        for line in contentLines {
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)

            // Image-only line
            if trimmed.isEmpty {
                if !line.imageFilenames.isEmpty {
                    if current != nil {
                        if current!.options.isEmpty {
                            current!.imageFilenames.append(contentsOf: line.imageFilenames)
                        } else if current!.options.last?.imageFilename == nil {
                            current!.options[current!.options.count - 1].imageFilename = line.imageFilenames.first
                            if line.imageFilenames.count > 1 {
                                current!.imageFilenames.append(contentsOf: line.imageFilenames.dropFirst())
                            }
                        } else {
                            current!.imageFilenames.append(contentsOf: line.imageFilenames)
                        }
                    }
                }
                continue
            }

            // Ignore section headers or stray VB metadata
            if matches(sectionHeaderRegex, in: trimmed) {
                pendingMarkerForNextOption = nil
                continue
            }
            if matches(vbScoreMetaRegex, in: trimmed) || matches(strayParenNumberRegex, in: trimmed) {
                continue
            }

            // Check standalone marker line (ví dụ ô riêng trong bảng Word chỉ có chữ "X" hoặc "*")
            if matches(standaloneMarkerRegex, in: trimmed), current != nil {
                pendingMarkerForNextOption = trimmed
                continue
            }

            // Check VB answer metadata: DA(45) = 1
            if let caps = capture(vbAnswerMetaRegex, in: trimmed), current != nil {
                if let idx = answerTokenToIndex(caps[0]) {
                    current!.explicitAnswerIndex = idx
                }
                pendingMarkerForNextOption = nil
                continue
            }

            // Check explicit answer line: "Đáp án đúng: C..."
            if let caps = capture(explicitAnswerRegex, in: trimmed), current != nil {
                if let idx = answerTokenToIndex(caps[0]) {
                    current!.explicitAnswerIndex = idx
                }
                inExplanation = false
                pendingMarkerForNextOption = nil
                continue
            }

            // Check explanation / note line
            if matches(explanationRegex, in: trimmed), current != nil {
                current!.explanationLines.append(trimmed)
                inExplanation = true
                pendingMarkerForNextOption = nil
                continue
            }

            // Check VB Option FIRST (must run before VB Question so CAU(103,3) is caught as an option!)
            if let caps = capture(vbOptionRegex, in: trimmed), current != nil {
                inExplanation = false
                let rawBody = cleanVBText(caps[1])
                appendOption(rawBody: rawBody, leadingMarker: pendingMarkerForNextOption, line: line, to: &current!)
                pendingMarkerForNextOption = nil
                continue
            }
            if let caps = capture(truncatedCommaOptionRegex, in: trimmed), current != nil {
                inExplanation = false
                let rawBody = cleanVBText(caps[1])
                appendOption(rawBody: rawBody, leadingMarker: pendingMarkerForNextOption, line: line, to: &current!)
                pendingMarkerForNextOption = nil
                continue
            }
            if let caps = capture(truncatedDigitOptionRegex, in: trimmed), current != nil {
                inExplanation = false
                let rawBody = cleanVBText(caps[1])
                appendOption(rawBody: rawBody, leadingMarker: pendingMarkerForNextOption, line: line, to: &current!)
                pendingMarkerForNextOption = nil
                continue
            }

            // Check VB Question: CAU(82) = ..., HA(1) = ..., HA) = ..., HA= ..., HA1) = ...
            if let caps = capture(vbQuestionRegex, in: trimmed) {
                flushCurrent()
                autoCounter += 1
                let body = cleanVBText(caps[0])
                var q = DraftQuestion(displayNumber: autoCounter)
                if !body.isEmpty { q.promptLines.append(body) }
                q.imageFilenames.append(contentsOf: line.imageFilenames)
                current = q
                continue
            }

            // Check standard "Câu X:" question
            if let caps = capture(cauQuestionRegex, in: trimmed) {
                flushCurrent()
                autoCounter += 1
                let numStr = caps[0].filter { $0.isNumber }
                let parsedNum = Int(numStr) ?? autoCounter
                let body = cleanOuterQuotes(caps[1])
                var q = DraftQuestion(displayNumber: parsedNum)
                if !body.isEmpty { q.promptLines.append(body) }
                q.imageFilenames.append(contentsOf: line.imageFilenames)
                current = q
                continue
            }

            // Check numbered question: "1. ...", "61.Bản rõ là?"
            if let caps = capture(numberedQuestionRegex, in: trimmed),
               let num = Int(caps[0]), num >= 1 && num <= 2500 {
                let body = caps[1].trimmingCharacters(in: .whitespaces)
                let shouldStartNew: Bool
                if current == nil {
                    shouldStartNew = !usesCauHeaders
                } else if current!.options.count >= 2 {
                    shouldStartNew = true
                } else if !usesCauHeaders && num == current!.displayNumber + 1 && (!current!.options.isEmpty || current!.extraUnlabeledLines.count >= 2) {
                    shouldStartNew = true
                } else if !usesCauHeaders && current!.promptLines.isEmpty && current!.options.isEmpty {
                    shouldStartNew = true
                } else {
                    shouldStartNew = false
                }

                if shouldStartNew && !body.isEmpty {
                    flushCurrent()
                    autoCounter += 1
                    var q = DraftQuestion(displayNumber: num)
                    q.promptLines.append(cleanOuterQuotes(body))
                    q.imageFilenames.append(contentsOf: line.imageFilenames)
                    current = q
                    continue
                }
            }

            // Check standard option: "A. ...", "X A. ...", "*B. ...", "a. ..."
            if let caps = capture(standardOptionRegex, in: trimmed), current != nil {
                let regexMarker = caps[0].trimmingCharacters(in: .whitespaces)
                let effectiveMarker = regexMarker.isEmpty ? pendingMarkerForNextOption : regexMarker
                let letter = caps[1].uppercased()
                let rawBody = caps[2]

                if isValidStandardOptionTransition(
                    letter: letter,
                    existingCount: current!.options.count,
                    hasLeadingMarker: effectiveMarker != nil
                ) {
                    inExplanation = false
                    appendOption(
                        rawBody: cleanOuterQuotes(rawBody),
                        leadingMarker: effectiveMarker,
                        line: line,
                        to: &current!
                    )
                    pendingMarkerForNextOption = nil
                    continue
                }
            }

            // Continuation lines
            pendingMarkerForNextOption = nil
            guard current != nil else { continue }

            if inExplanation {
                current!.explanationLines.append(trimmed)
            } else if !current!.options.isEmpty {
                let cleaned = cleanVBText(trimmed)
                if !cleaned.isEmpty {
                    let lastIdx = current!.options.count - 1
                    let sep = current!.options[lastIdx].text.isEmpty ? "" : " "
                    current!.options[lastIdx].text += sep + cleaned
                    if current!.options[lastIdx].text.hasSuffix("*") && current!.options[lastIdx].markerMethod == nil {
                        current!.options[lastIdx].text = String(current!.options[lastIdx].text.dropLast()).trimmingCharacters(in: .whitespaces)
                        current!.options[lastIdx].markerMethod = .markerStar
                    }
                    if let img = line.imageFilenames.first, current!.options[lastIdx].imageFilename == nil {
                        current!.options[lastIdx].imageFilename = img
                    }
                }
            } else {
                // No explicit options yet: could be prompt text, VB multiline prompt, OR unlabeled options
                if current!.promptLines.isEmpty {
                    let cleaned = cleanVBText(trimmed)
                    if !cleaned.isEmpty {
                        current!.promptLines.append(cleaned)
                    }
                    current!.imageFilenames.append(contentsOf: line.imageFilenames)
                } else {
                    current!.extraUnlabeledLines.append(line)
                    current!.imageFilenames.append(contentsOf: line.imageFilenames)
                }
            }
        }
        flushCurrent()

        // Step 4: Finalize DraftQuestions into QuizQuestions
        var finalQuestions: [QuizQuestion] = []
        var defaultedIndices: [Int] = []
        var incompleteIndices: [Int] = []
        let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]

        for (idx, var draft) in drafts.enumerated() {
            let seqNum = idx + 1

            // Resolve unlabeled extra lines (either prompt continuation or unlabeled 4-line options)
            resolveUnlabeledLines(in: &draft)

            let prompt = draft.promptLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if prompt.isEmpty && draft.options.isEmpty && draft.imageFilenames.isEmpty {
                continue
            }

            // Build options array
            var options: [QuizOption] = []
            for (optIdx, dOpt) in draft.options.enumerated() {
                let label = optIdx < letters.count ? letters[optIdx] : "\(optIdx + 1)"
                options.append(QuizOption(label: label, text: dOpt.text, imageFilename: dOpt.imageFilename))
            }

            // Apply trailing answer key map if no explicit key found yet
            if draft.explicitAnswerIndex == nil, let mapped = trailingKeyMap[draft.displayNumber] {
                draft.explicitAnswerIndex = mapped
            }

            // Determine correct answer + detection method
            let (correctIdx, method) = detectCorrectAnswer(draft: draft, optionCount: options.count)

            var needsReview = false
            var warningMsg: String? = nil

            if options.count < 2 {
                needsReview = true
                warningMsg = options.isEmpty
                    ? "Câu hỏi không có phương án A/B/C/D (có thể là câu tự luận hoặc lỗi định dạng)."
                    : "Câu hỏi chỉ có 1 phương án/gợi ý (dạng ôn tập ngắn)."
                incompleteIndices.append(seqNum)
            } else if method == .defaultedToA {
                needsReview = true
                warningMsg = "Không tìm thấy dấu hiệu đáp án đúng trong tệp — đã tự động gán mặc định là A."
                defaultedIndices.append(seqNum)
            } else if options.contains(where: { $0.text.trimmingCharacters(in: .whitespaces).isEmpty && $0.imageFilename == nil }) {
                needsReview = true
                warningMsg = "Có phương án bị trống nội dung trong tệp gốc."
            }

            let explanation = draft.explanationLines.isEmpty ? nil : draft.explanationLines.joined(separator: "\n")

            let question = QuizQuestion(
                originalNumber: draft.displayNumber,
                prompt: prompt.isEmpty ? "(Câu hỏi không có nội dung chữ — xem hình ảnh)" : prompt,
                imageFilenames: draft.imageFilenames,
                options: options,
                correctOptionIndex: min(correctIdx, max(0, options.count - 1)),
                detectionMethod: method,
                needsReview: needsReview,
                warningMessage: warningMsg,
                explanation: explanation
            )
            finalQuestions.append(question)
        }

        // Compose mandatory summary warnings for the user
        if tcvn3Count > 0 {
            warnings.append("Đã tự động giải mã \(tcvn3Count) dòng bị lỗi font TCVN3 (.VnTime) sang tiếng Việt Unicode chuẩn.")
        }
        if !defaultedIndices.isEmpty {
            let preview = defaultedIndices.prefix(12).map { "Câu \($0)" }.joined(separator: ", ")
            let suffix = defaultedIndices.count > 12 ? " và \(defaultedIndices.count - 12) câu khác" : ""
            warnings.append("⚠️ Không tìm thấy đáp án đúng ở \(defaultedIndices.count) câu (\(preview)\(suffix)) → Đã mặc định đáp án đúng là A. Bạn có thể kiểm tra hoặc chỉnh đáp án hàng loạt A/B/C/D.")
        }
        if !incompleteIndices.isEmpty {
            warnings.append("Phát hiện \(incompleteIndices.count) câu không đủ phương án trắc nghiệm (dạng tự luận / ôn tập ngắn) — sẽ được đánh dấu cần kiểm tra.")
        }
        if finalQuestions.isEmpty {
            warnings.append("Không nhận diện được câu hỏi nào từ tệp. Hãy kiểm tra lại định dạng tệp nguồn.")
        }

        return QuizDeck(
            title: document.title,
            sourceFilename: document.sourceFilename,
            sourceType: document.sourceType,
            questions: finalQuestions,
            importWarnings: warnings,
            tcvn3ConvertedCount: tcvn3Count
        )
    }

    // MARK: - Whitespace Normalization

    private static func normalizeWhitespace(_ input: String) -> String {
        var out = ""
        out.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0x00A0, 0x1680, 0x2000...0x200A, 0x202F, 0x205F, 0x3000, 0x0009:
                out.append(" ")
            case 0x200B, 0x200C, 0x200D, 0xFEFF:
                continue
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    // MARK: - Unlabeled Line Resolution

    private static func resolveUnlabeledLines(in draft: inout DraftQuestion) {
        guard !draft.extraUnlabeledLines.isEmpty else { return }

        // If explicit options (A/B/C/D or DA/TA) were already parsed, any extra lines
        // collected before the first option are multiline prompt continuations!
        if !draft.options.isEmpty {
            for extra in draft.extraUnlabeledLines {
                let cleaned = cleanVBText(extra.text)
                if !cleaned.isEmpty {
                    draft.promptLines.append(cleaned)
                }
            }
            draft.extraUnlabeledLines.removeAll()
            return
        }

        let extras = draft.extraUnlabeledLines
        let texts = extras.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !texts.isEmpty else { return }

        // Check if this is VB multiline continuation ("& vbCrLf & _")
        let hasVBContinuation = draft.promptLines.contains { $0.contains("vbCrLf") || $0.hasSuffix("_") }
            || texts.contains { $0.contains("vbCrLf") || $0.hasSuffix("_") }
        if hasVBContinuation {
            for t in texts {
                let cleaned = cleanVBText(t)
                if !cleaned.isEmpty { draft.promptLines.append(cleaned) }
            }
            return
        }

        // Case 1: Single/multiple dash lines like "- Chia sẻ tài nguyên..." (short answer)
        if texts.count == 1 && texts[0].hasPrefix("-") {
            let answerText = String(texts[0].dropFirst()).trimmingCharacters(in: .whitespaces)
            if !answerText.isEmpty {
                draft.options.append(DraftOption(
                    text: answerText,
                    imageFilename: nil,
                    boldRatio: extras[0].boldRatio,
                    underlineRatio: extras[0].underlineRatio,
                    colorRatio: extras[0].colorRatio,
                    highlightRatio: extras[0].highlightRatio,
                    leadingBold: extras[0].leadingBold,
                    leadingUnderline: extras[0].leadingUnderline,
                    leadingColored: extras[0].leadingColored,
                    markerMethod: .explicitKey
                ))
            }
            return
        }

        // Case 2: Unlabeled 4-option multiple choice (4 lines, one ends/starts with "*" or distinct format)
        let hasStarOption = texts.contains { $0.hasSuffix("*") || $0.hasPrefix("*") }
        let hasDistinctFormat = extras.filter { $0.isSignificantlyBold || $0.hasDistinctColorOrHighlight || $0.isSignificantlyUnderlined }.count == 1
        let looksLikeFourOptions = (texts.count >= 2 && texts.count <= 6 && (hasStarOption || hasDistinctFormat))
            || (texts.count == 4 && !texts.contains { $0.hasPrefix("-") })

        if looksLikeFourOptions {
            for line in extras {
                let t = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                var body = t
                var marker: AnswerDetectionMethod? = nil
                if body.hasPrefix("*") {
                    body = String(body.dropFirst()).trimmingCharacters(in: .whitespaces)
                    marker = .markerStar
                } else if body.hasSuffix("*") {
                    body = String(body.dropLast()).trimmingCharacters(in: .whitespaces)
                    marker = .markerStar
                }
                draft.options.append(DraftOption(
                    text: body,
                    imageFilename: line.imageFilenames.first,
                    boldRatio: line.boldRatio,
                    underlineRatio: line.underlineRatio,
                    colorRatio: line.colorRatio,
                    highlightRatio: line.highlightRatio,
                    leadingBold: line.leadingBold,
                    leadingUnderline: line.leadingUnderline,
                    leadingColored: line.leadingColored,
                    markerMethod: marker
                ))
            }
        } else {
            // Otherwise treat as multiline prompt continuation
            for t in texts {
                let cleaned = cleanVBText(t)
                if !cleaned.isEmpty {
                    draft.promptLines.append(cleaned)
                }
            }
        }
    }

    // MARK: - Option Building & Answer Detection

    private static func appendOption(
        rawBody: String,
        leadingMarker: String?,
        line: ExtractedLine,
        to draft: inout DraftQuestion
    ) {
        var text = rawBody.trimmingCharacters(in: .whitespacesAndNewlines)
        var marker: AnswerDetectionMethod? = nil

        // Leading marker from regex (X, *, ✓, [x], etc.)
        if let m = leadingMarker?.trimmingCharacters(in: .whitespaces), !m.isEmpty {
            if m.hasPrefix("*") {
                marker = .markerStar
            } else {
                marker = .markerX
            }
        }

        // Bracket marker inside option text: "[Đáp án theo .exe]", "[Đáp án đúng]", "(Đúng)"
        let nsText = text as NSString
        if bracketAnswerMarkerRegex.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length)) != nil {
            text = bracketAnswerMarkerRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(location: 0, length: nsText.length),
                withTemplate: " "
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if marker == nil {
                marker = .markerBracket
            }
        }

        // Trailing asterisk marker (e.g., "Phương tiện truyền*")
        if text.hasSuffix("*") && !text.hasSuffix("**") {
            text = String(text.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            if marker == nil {
                marker = .markerStar
            }
        }

        // Leading checkmark inside body
        for sym in ["✓", "✔", "√"] {
            if text.hasPrefix(sym) {
                text = String(text.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
                if marker == nil {
                    marker = .markerX
                }
            }
        }

        draft.options.append(DraftOption(
            text: text,
            imageFilename: line.imageFilenames.first,
            boldRatio: line.boldRatio,
            underlineRatio: line.underlineRatio,
            colorRatio: line.colorRatio,
            highlightRatio: line.highlightRatio,
            leadingBold: line.leadingBold,
            leadingUnderline: line.leadingUnderline,
            leadingColored: line.leadingColored,
            markerMethod: marker
        ))
    }

    private static func detectCorrectAnswer(draft: DraftQuestion, optionCount: Int) -> (Int, AnswerDetectionMethod) {
        guard optionCount > 0 else { return (0, .defaultedToA) }

        // Priority 1: Explicit key line ("Đáp án đúng: C", "DA(45) = 1", or trailing key table)
        if let exp = draft.explicitAnswerIndex, exp >= 0 && exp < optionCount {
            return (exp, .explicitKey)
        }

        // Priority 2: Explicit inline option marker (X, *, [Đáp án])
        if let idx = draft.options.firstIndex(where: { $0.markerMethod != nil }),
           let method = draft.options[idx].markerMethod {
            return (idx, method)
        }

        // Priority 3: Color or Highlight formatting (unique standout option)
        if let idx = standoutOptionIndex(in: draft.options, score: { max($0.colorRatio, $0.highlightRatio) }, minScore: 0.25, minGap: 0.20) {
            return (idx, .colorOrHighlight)
        }

        // Priority 4: Underline formatting (unique standout option)
        if let idx = standoutOptionIndex(in: draft.options, score: { $0.underlineRatio }, minScore: 0.30, minGap: 0.25) {
            return (idx, .underlineFormat)
        }

        // Priority 5: Bold formatting (unique standout option)
        if let idx = standoutOptionIndex(in: draft.options, score: { $0.boldRatio }, minScore: 0.45, minGap: 0.30) {
            return (idx, .boldFormat)
        }

        // Priority 5.5: Chỉ riêng chữ cái đầu (A. / B. / C. / D.) được tô màu, gạch chân hoặc in đậm duy nhất 1 phương án
        if optionCount >= 2 {
            let coloredLeads = draft.options.enumerated().filter { $0.element.leadingColored }
            if coloredLeads.count == 1 {
                return (coloredLeads[0].offset, .colorOrHighlight)
            }
            let underlineLeads = draft.options.enumerated().filter { $0.element.leadingUnderline }
            if underlineLeads.count == 1 {
                return (underlineLeads[0].offset, .underlineFormat)
            }
            let boldLeads = draft.options.enumerated().filter { $0.element.leadingBold }
            if boldLeads.count == 1 {
                return (boldLeads[0].offset, .boldFormat)
            }
        }

        // Priority 6: Fallback to A (0) and flag for user notification
        return (0, .defaultedToA)
    }

    private static func standoutOptionIndex(
        in options: [DraftOption],
        score: (DraftOption) -> Double,
        minScore: Double,
        minGap: Double
    ) -> Int? {
        guard options.count >= 2 else { return nil }
        let scored = options.enumerated().map { ($0.offset, score($0.element)) }.sorted { $0.1 > $1.1 }
        let best = scored[0]
        let second = scored[1]
        if best.1 >= minScore && (best.1 - second.1) >= minGap {
            return best.0
        }
        return nil
    }

    // MARK: - Helpers

    private static func isValidStandardOptionTransition(letter: String, existingCount: Int, hasLeadingMarker: Bool) -> Bool {
        let map = ["A": 0, "B": 1, "C": 2, "D": 3, "E": 4, "F": 5]
        guard let idx = map[letter] else { return false }
        if hasLeadingMarker {
            return idx >= existingCount || existingCount == 0
        }
        if existingCount == 0 {
            return idx == 0
        }
        return idx >= existingCount && idx <= 5 && existingCount <= 5
    }

    private static func splitInlineOptionsIfNeeded(_ line: ExtractedLine) -> [ExtractedLine] {
        let text = line.text
        // Only split if line starts with A. and contains separated B./C./D. (e.g., "A. 10   B. 20   C. 30   D. 40")
        let pattern = #"(?=\s{2,}(?:(?:\*\s*|\[[xX✓✔]\]\s*|\([xX✓✔]\)\s*|[xX✓✔√→>]\s+))?[B-Fb-f]\s*[.):](?:\s+|$))"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [line] }
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [line] }

        // Confirm line starts with an option A
        guard capture(standardOptionRegex, in: text.trimmingCharacters(in: .whitespaces)) != nil else {
            return [line]
        }

        var parts: [ExtractedLine] = []
        var lastLoc = 0
        for m in matches {
            let chunk = ns.substring(with: NSRange(location: lastLoc, length: m.range.location - lastLoc))
                .trimmingCharacters(in: .whitespaces)
            if !chunk.isEmpty {
                var sub = line
                sub.text = chunk
                sub.imageFilenames = parts.isEmpty ? line.imageFilenames : []
                parts.append(sub)
            }
            lastLoc = m.range.location
        }
        let tail = ns.substring(from: lastLoc).trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty {
            var sub = line
            sub.text = tail
            sub.imageFilenames = []
            parts.append(sub)
        }
        return parts.isEmpty ? [line] : parts
    }

    private static func extractTrailingAnswerKey(
        from lines: [ExtractedLine],
        keyMap: inout [Int: Int]
    ) -> [ExtractedLine] {
        // Look in the last 25% of document for a standalone "ĐÁP ÁN" header followed by compact pairs like "1.A 2.B 3.C"
        let startSearch = max(0, lines.count * 3 / 4)
        var headerIdx: Int? = nil
        let keyHeader = regex(#"^(?:BẢNG\s*)?ĐÁP\s*ÁN(?:\s*THAM\s*KHẢO|\s*CHÍNH\s*THỨC)?\s*:?\s*$"#, options: [.caseInsensitive])

        for i in startSearch..<lines.count {
            let t = lines[i].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if matches(keyHeader, in: t) {
                headerIdx = i
                break
            }
        }
        guard let cutIdx = headerIdx else { return lines }

        var foundPairs: [Int: Int] = [:]
        for i in (cutIdx + 1)..<lines.count {
            let t = lines[i].text
            let ns = t as NSString
            let allMatches = trailingKeyPairRegex.matches(in: t, range: NSRange(location: 0, length: ns.length))
            for m in allMatches {
                if let qNum = Int(ns.substring(with: m.range(at: 1))),
                   let ansIdx = answerTokenToIndex(ns.substring(with: m.range(at: 2))) {
                    foundPairs[qNum] = ansIdx
                }
            }
        }

        if foundPairs.count >= 3 {
            keyMap = foundPairs
            return Array(lines.prefix(cutIdx))
        }
        return lines
    }

    private static func cleanVBText(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip VB line continuation syntax: & vbCrLf & _, & vbCrLf, & _
        let vbTrail = regex(#"\s*&\s*(?:vbCrLf|vbNewLine|vbLf|Chr\(13\))(?:\s*&\s*_)?\s*$"#, options: [.caseInsensitive])
        s = vbTrail.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        let underTrail = regex(#"\s*&\s*_\s*$"#)
        s = underTrail.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        s = cleanOuterQuotes(s)
        return s
    }

    private static func cleanOuterQuotes(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let quotePairs: [(Character, Character)] = [
            ("\"", "\""),
            ("\u{201C}", "\u{201D}"),
            ("\u{201C}", "\""),
            ("\"", "\u{201D}")
        ]
        for (openQ, closeQ) in quotePairs {
            if s.first == openQ && s.last == closeQ && s.count >= 2 {
                s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        // Also strip stray unbalanced single leading/trailing quote from broken VB dumps
        if (s.first == "\"" || s.first == "\u{201C}") && !s.dropFirst().contains("\"") && !s.dropFirst().contains("\u{201D}") {
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if (s.last == "\"" || s.last == "\u{201D}") && !s.dropLast().contains("\"") && !s.dropLast().contains("\u{201C}") {
            s = String(s.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    private static func looksLikeQuestionOrOption(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return matches(cauQuestionRegex, in: t)
            || matches(vbQuestionRegex, in: t)
            || matches(vbOptionRegex, in: t)
            || matches(standardOptionRegex, in: t)
    }

    private static func answerTokenToIndex(_ token: String) -> Int? {
        let upper = token.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch upper {
        case "A", "1": return 0
        case "B", "2": return 1
        case "C", "3": return 2
        case "D", "4": return 3
        case "E", "5": return 4
        case "F", "6": return 5
        default: return nil
        }
    }

    private static func matches(_ re: NSRegularExpression, in text: String) -> Bool {
        let ns = text as NSString
        return re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static func capture(_ re: NSRegularExpression, in text: String) -> [String]? {
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        var results: [String] = []
        for i in 1..<m.numberOfRanges {
            let r = m.range(at: i)
            if r.location != NSNotFound {
                results.append(ns.substring(with: r))
            } else {
                results.append("")
            }
        }
        return results
    }
}
