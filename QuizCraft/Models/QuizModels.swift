import Foundation

enum AnswerDetectionMethod: String, Codable, CaseIterable {
    case explicitKey
    case markerX
    case markerStar
    case markerBracket
    case boldFormat
    case colorOrHighlight
    case underlineFormat
    case defaultedToA
    case manualEdit

    var displayName: String {
        switch self {
        case .explicitKey: return "Dòng đáp án (Đáp án / DA=)"
        case .markerX: return "Dấu X trước đáp án"
        case .markerStar: return "Dấu * đánh dấu"
        case .markerBracket: return "Thẻ [Đáp án]"
        case .boldFormat: return "Chữ in đậm"
        case .colorOrHighlight: return "Màu chữ / Tô nền"
        case .underlineFormat: return "Gạch chân"
        case .defaultedToA: return "Mặc định A (chưa tìm thấy)"
        case .manualEdit: return "Chỉnh sửa thủ công"
        }
    }

    var isAutoDetected: Bool {
        switch self {
        case .defaultedToA: return false
        default: return true
        }
    }
}

struct QuizOption: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var label: String
    var text: String
    var imageFilename: String?

    init(id: UUID = UUID(), label: String, text: String, imageFilename: String? = nil) {
        self.id = id
        self.label = label
        self.text = text
        self.imageFilename = imageFilename
    }
}

struct QuizQuestion: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var originalNumber: Int
    var prompt: String
    var imageFilenames: [String]
    var options: [QuizOption]
    var correctOptionIndex: Int
    var detectionMethod: AnswerDetectionMethod
    var needsReview: Bool
    var warningMessage: String?
    var explanation: String?

    init(
        id: UUID = UUID(),
        originalNumber: Int,
        prompt: String,
        imageFilenames: [String] = [],
        options: [QuizOption],
        correctOptionIndex: Int = 0,
        detectionMethod: AnswerDetectionMethod = .defaultedToA,
        needsReview: Bool = false,
        warningMessage: String? = nil,
        explanation: String? = nil
    ) {
        self.id = id
        self.originalNumber = originalNumber
        self.prompt = prompt
        self.imageFilenames = imageFilenames
        self.options = options
        self.correctOptionIndex = correctOptionIndex
        self.detectionMethod = detectionMethod
        self.needsReview = needsReview
        self.warningMessage = warningMessage
        self.explanation = explanation
    }

    var correctLetter: String {
        let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]
        if correctOptionIndex >= 0 && correctOptionIndex < letters.count {
            return letters[correctOptionIndex]
        }
        return "A"
    }
}

struct QuizDeck: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var sourceFilename: String
    var sourceType: String
    var createdAt: Date = Date()
    var questions: [QuizQuestion]
    var importWarnings: [String] = []
    var tcvn3ConvertedCount: Int = 0

    var defaultedToACount: Int {
        questions.filter { $0.detectionMethod == .defaultedToA }.count
    }

    var needsReviewCount: Int {
        questions.filter { $0.needsReview || $0.detectionMethod == .defaultedToA }.count
    }

    var imageQuestionCount: Int {
        questions.filter { !$0.imageFilenames.isEmpty || $0.options.contains { $0.imageFilename != nil } }.count
    }
}

struct QuizSessionConfig: Hashable {
    var useAllQuestions: Bool = true
    var questionCount: Int = 20
    var shuffleQuestions: Bool = true
    var shuffleOptions: Bool = true
    var instantFeedback: Bool = true
    var timeLimitMinutes: Int = 0 // 0 = không giới hạn
}

struct ActiveQuizItem: Identifiable, Hashable {
    let id: UUID = UUID()
    let question: QuizQuestion
    let displayOptions: [QuizOption]
    let correctDisplayIndex: Int
    var selectedDisplayIndex: Int? = nil

    var isAnswered: Bool { selectedDisplayIndex != nil }
    var isCorrect: Bool { selectedDisplayIndex == correctDisplayIndex }

    static let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]

    static func buildItems(from deck: QuizDeck, config: QuizSessionConfig) -> [ActiveQuizItem] {
        // Đồng bộ với QuizSetupSheet và DeckDetailView: chỉ lấy câu có ít nhất 2 phương án
        var pool = deck.questions.filter { $0.options.count >= 2 }
        if config.shuffleQuestions {
            pool.shuffle()
        }
        if !config.useAllQuestions {
            let limit = max(1, min(config.questionCount, pool.count))
            pool = Array(pool.prefix(limit))
        }

        return pool.map { q in
            let safeCorrect = (q.correctOptionIndex >= 0 && q.correctOptionIndex < q.options.count) ? q.correctOptionIndex : 0
            if config.shuffleOptions && q.options.count > 1 {
                var indexed = q.options.enumerated().map { ($0.offset, $0.element) }
                indexed.shuffle()
                var newCorrect = 0
                var newOptions: [QuizOption] = []
                for (newIdx, pair) in indexed.enumerated() {
                    if pair.0 == safeCorrect {
                        newCorrect = newIdx
                    }
                    let label = newIdx < letters.count ? letters[newIdx] : "\(newIdx + 1)"
                    newOptions.append(QuizOption(id: pair.1.id, label: label, text: pair.1.text, imageFilename: pair.1.imageFilename))
                }
                return ActiveQuizItem(question: q, displayOptions: newOptions, correctDisplayIndex: newCorrect)
            } else {
                let normalized = q.options.enumerated().map { idx, opt -> QuizOption in
                    let label = idx < letters.count ? letters[idx] : "\(idx + 1)"
                    return QuizOption(id: opt.id, label: label, text: opt.text, imageFilename: opt.imageFilename)
                }
                return ActiveQuizItem(question: q, displayOptions: normalized, correctDisplayIndex: safeCorrect)
            }
        }
    }
}

struct QuizHistoryRecord: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var deckId: UUID
    var deckTitle: String
    var completedAt: Date = Date()
    var correctCount: Int
    var totalCount: Int
    var durationSeconds: Int

    var scoreOutOf10: Double {
        guard totalCount > 0 else { return 0 }
        return (Double(correctCount) / Double(totalCount)) * 10.0
    }
}
