import SwiftUI

struct QuizSetupSheet: View {
    let deck: QuizDeck
    var onStart: (QuizSessionConfig) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var useAllQuestions: Bool = true
    @State private var questionCount: Int = 20
    @State private var shuffleQuestions: Bool = true
    @State private var shuffleOptions: Bool = true
    @State private var instantFeedback: Bool = true
    @State private var timeLimitMinutes: Int = 0

    private var eligibleCount: Int {
        deck.questions.filter { $0.options.count >= 2 }.count
    }

    private let timeOptions = [0, 10, 15, 30, 45, 60, 90]

    var body: some View {
        NavigationStack {
            Form {
                Section("Số lượng câu hỏi (khả dụng: \(eligibleCount) câu trắc nghiệm)") {
                    Toggle("Làm tất cả (\(eligibleCount) câu)", isOn: $useAllQuestions)

                    if !useAllQuestions && eligibleCount > 1 {
                        Stepper("Số câu làm: \(questionCount)", value: $questionCount, in: 1...eligibleCount)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach([10, 20, 30, 40, 50, 60, 100].filter { $0 < eligibleCount }, id: \.self) { preset in
                                    Button("\(preset) câu") {
                                        questionCount = preset
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(questionCount == preset ? .accentColor : .secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("Trộn đề thi") {
                    Toggle(isOn: $shuffleQuestions) {
                        Label("Trộn thứ tự câu hỏi", systemImage: "shuffle")
                    }
                    Toggle(isOn: $shuffleOptions) {
                        Label("Trộn thứ tự đáp án A, B, C, D", systemImage: "arrow.triangle.2.circlepath")
                    }
                }

                Section("Chế độ làm bài") {
                    Picker("Chế độ", selection: $instantFeedback) {
                        Text("Luyện tập (hiện đúng/sai ngay)").tag(true)
                        Text("Thi thử (chấm điểm khi nộp bài)").tag(false)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Thời gian làm bài") {
                    Picker("Giới hạn thời gian", selection: $timeLimitMinutes) {
                        ForEach(timeOptions, id: \.self) { mins in
                            Text(mins == 0 ? "Không giới hạn" : "\(mins) phút").tag(mins)
                        }
                    }
                }

                if deck.defaultedToACount > 0 {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text("Đề này còn \(deck.defaultedToACount) câu đang dùng đáp án mặc định A. Bạn vẫn có thể làm bài hoặc quay lại chỉnh đáp án hàng loạt trước.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Thiết lập bài kiểm tra")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                questionCount = min(20, max(1, eligibleCount))
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bắt đầu") {
                        let cfg = QuizSessionConfig(
                            useAllQuestions: useAllQuestions,
                            questionCount: min(questionCount, max(1, eligibleCount)),
                            shuffleQuestions: shuffleQuestions,
                            shuffleOptions: shuffleOptions,
                            instantFeedback: instantFeedback,
                            timeLimitMinutes: timeLimitMinutes
                        )
                        dismiss()
                        onStart(cfg)
                    }
                    .bold()
                    .disabled(eligibleCount == 0)
                }
            }
        }
    }
}
