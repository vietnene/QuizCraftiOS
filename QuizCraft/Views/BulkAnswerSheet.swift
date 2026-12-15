import SwiftUI

struct BulkAnswerSheet: View {
    @Binding var deck: QuizDeck
    var onSave: (QuizDeck) -> Void

    @Environment(\.dismiss) private var dismiss

    enum BulkScope: String, CaseIterable, Identifiable {
        case defaultedOnly = "Chỉ câu mặc định A / chưa có đáp án"
        case allQuestions = "Tất cả câu hỏi trong đề"
        case customRange = "Theo khoảng câu hỏi"

        var id: String { rawValue }
    }

    @State private var scope: BulkScope = .defaultedOnly
    @State private var selectedAnswerIndex: Int = 0
    @State private var rangeStart: Int = 1
    @State private var rangeEnd: Int = 1
    @State private var clearReviewFlag: Bool = true

    private let letters = ["A", "B", "C", "D"]

    private var affectedCount: Int {
        switch scope {
        case .defaultedOnly:
            return deck.questions.filter { $0.detectionMethod == .defaultedToA && $0.options.count >= 2 }.count
        case .allQuestions:
            return deck.questions.filter { $0.options.count >= 2 }.count
        case .customRange:
            let lo = max(1, min(rangeStart, rangeEnd))
            let hi = min(deck.questions.count, max(rangeStart, rangeEnd))
            guard lo <= hi else { return 0 }
            return (lo...hi).filter { deck.questions[$0 - 1].options.count >= 2 }.count
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Phạm vi áp dụng") {
                    Picker("Chọn nhóm câu", selection: $scope) {
                        ForEach(BulkScope.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()

                    if scope == .customRange && !deck.questions.isEmpty {
                        Stepper("Từ câu: \(rangeStart)", value: $rangeStart, in: 1...max(1, deck.questions.count))
                        Stepper("Đến câu: \(rangeEnd)", value: $rangeEnd, in: 1...max(1, deck.questions.count))
                    }
                }

                Section("Chọn đáp án đúng mặc định hàng loạt") {
                    HStack(spacing: 12) {
                        ForEach(0..<4, id: \.self) { idx in
                            Button {
                                selectedAnswerIndex = idx
                            } label: {
                                Text(letters[idx])
                                    .font(.title2.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(selectedAnswerIndex == idx ? Color.accentColor : Color(.secondarySystemGroupedBackground))
                                    .foregroundColor(selectedAnswerIndex == idx ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(selectedAnswerIndex == idx ? Color.accentColor : Color(.separator), lineWidth: 1.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)

                    Toggle("Đánh dấu đã kiểm tra xong (tắt cảnh báo)", isOn: $clearReviewFlag)
                }

                Section {
                    HStack {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(.accentColor)
                        Text("Sẽ cập nhật đáp án đúng thành **\(letters[selectedAnswerIndex])** cho **\(affectedCount)** câu hỏi.")
                            .font(.subheadline)
                    }
                }
            }
            .navigationTitle("Chỉnh đáp án hàng loạt")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                rangeStart = 1
                rangeEnd = max(1, deck.questions.count)
                if deck.defaultedToACount == 0 {
                    scope = .allQuestions
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Áp dụng") {
                        applyBulkUpdate()
                        dismiss()
                    }
                    .bold()
                    .disabled(affectedCount == 0)
                }
            }
        }
    }

    private func applyBulkUpdate() {
        var updated = deck
        let lo = max(1, min(rangeStart, rangeEnd))
        let hi = min(updated.questions.count, max(rangeStart, rangeEnd))

        for i in updated.questions.indices {
            guard updated.questions[i].options.count >= 2 else { continue }
            let shouldUpdate: Bool
            switch scope {
            case .defaultedOnly:
                shouldUpdate = updated.questions[i].detectionMethod == .defaultedToA
            case .allQuestions:
                shouldUpdate = true
            case .customRange:
                let oneBased = i + 1
                shouldUpdate = (oneBased >= lo && oneBased <= hi)
            }

            if shouldUpdate {
                let safeIdx = min(selectedAnswerIndex, updated.questions[i].options.count - 1)
                updated.questions[i].correctOptionIndex = safeIdx
                updated.questions[i].detectionMethod = .manualEdit
                if clearReviewFlag {
                    updated.questions[i].needsReview = false
                    updated.questions[i].warningMessage = nil
                }
            }
        }

        deck = updated
        onSave(updated)
    }
}
