import SwiftUI

struct QuizRunnerView: View {
    let deck: QuizDeck
    let config: QuizSessionConfig

    @EnvironmentObject var storage: QuizStorage
    @Environment(\.dismiss) private var dismiss

    @State private var items: [ActiveQuizItem] = []
    @State private var currentIndex: Int = 0
    @State private var elapsedSeconds: Int = 0
    @State private var isFinished: Bool = false
    @State private var showNavigatorSheet: Bool = false
    @State private var showSubmitConfirm: Bool = false
    @State private var showExitConfirm: Bool = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var answeredCount: Int {
        items.filter { $0.isAnswered }.count
    }

    private var remainingSeconds: Int? {
        guard config.timeLimitMinutes > 0 else { return nil }
        return max(0, config.timeLimitMinutes * 60 - elapsedSeconds)
    }

    var body: some View {
        NavigationStack {
            Group {
                if isFinished {
                    QuizResultView(
                        deckTitle: deck.title,
                        items: items,
                        durationSeconds: elapsedSeconds,
                        onRetryWrongOnly: startWrongRetry,
                        onRetakeShuffled: startFreshSession,
                        onFinish: { dismiss() }
                    )
                } else if items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.questionmark")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("Không có câu hỏi trắc nghiệm hợp lệ để làm bài.")
                            .foregroundColor(.secondary)
                        Button("Quay lại") { dismiss() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else {
                    activeQuizContent
                }
            }
            .onAppear {
                if items.isEmpty {
                    startFreshSession()
                }
            }
            .onReceive(timer) { _ in
                guard !isFinished && !items.isEmpty else { return }
                elapsedSeconds += 1
                if let rem = remainingSeconds, rem == 0 {
                    finishQuiz()
                }
            }
            .sheet(isPresented: $showNavigatorSheet) {
                questionGridSheet
            }
            .alert("Nộp bài kiểm tra?", isPresented: $showSubmitConfirm) {
                Button("Hủy", role: .cancel) {}
                Button("Nộp bài", role: .destructive) {
                    finishQuiz()
                }
            } message: {
                let unanswered = items.count - answeredCount
                if unanswered > 0 {
                    Text("Bạn còn \(unanswered) câu chưa trả lời. Bạn có chắc chắn muốn nộp bài ngay?")
                } else {
                    Text("Bạn đã hoàn thành \(answeredCount)/\(items.count) câu. Xác nhận nộp bài để chấm điểm?")
                }
            }
            .alert("Thoát bài kiểm tra?", isPresented: $showExitConfirm) {
                Button("Tiếp tục làm", role: .cancel) {}
                Button("Thoát", role: .destructive) { dismiss() }
            } message: {
                Text("Tiến trình bài làm hiện tại sẽ không được lưu.")
            }
        }
    }

    private var activeQuizContent: some View {
        let currentItem = items[currentIndex]

        return VStack(spacing: 0) {
            // Top progress bar
            VStack(spacing: 6) {
                HStack {
                    Text("Câu \(currentIndex + 1) / \(items.count)")
                        .font(.subheadline.bold())

                    Spacer()

                    if let rem = remainingSeconds {
                        Label(formatClock(rem), systemImage: "timer")
                            .font(.subheadline.monospacedDigit().bold())
                            .foregroundColor(rem < 60 ? .red : .accentColor)
                    } else {
                        Label(formatClock(elapsedSeconds), systemImage: "clock")
                            .font(.subheadline.monospacedDigit())
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    Text("Đã làm: \(answeredCount)/\(items.count)")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                }

                ProgressView(value: Double(answeredCount), total: Double(max(1, items.count)))
                    .tint(.accentColor)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground))

            // Main question scroll view
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Prompt Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Câu \(currentIndex + 1)")
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.15))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())

                            if currentItem.question.detectionMethod == .defaultedToA {
                                Text("Đáp án mặc định A")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.18))
                                    .foregroundColor(.orange)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                        }

                        Text(currentItem.question.prompt)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)

                        ForEach(currentItem.question.imageFilenames, id: \.self) { img in
                            QuizImageThumbnail(filename: img, maxHeight: 260)
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // Options
                    VStack(spacing: 10) {
                        ForEach(currentItem.displayOptions.indices, id: \.self) { optIdx in
                            optionButton(item: currentItem, optIndex: optIdx)
                        }
                    }

                    // Instant feedback explanation
                    if config.instantFeedback && currentItem.isAnswered {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(
                                currentItem.isCorrect ? "Chính xác!" : "Chưa đúng — Đáp án đúng là \(currentItem.displayOptions[currentItem.correctDisplayIndex].label)",
                                systemImage: currentItem.isCorrect ? "checkmark.seal.fill" : "xmark.octagon.fill"
                            )
                            .font(.subheadline.bold())
                            .foregroundColor(currentItem.isCorrect ? .green : .red)

                            if let exp = currentItem.question.explanation, !exp.isEmpty {
                                Text(exp)
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((currentItem.isCorrect ? Color.green : Color.red).opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))

            // Bottom Navigation Bar
            HStack(spacing: 12) {
                Button {
                    if currentIndex > 0 { currentIndex -= 1 }
                } label: {
                    Label("Trước", systemImage: "chevron.left")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .disabled(currentIndex == 0)

                Button {
                    showNavigatorSheet = true
                } label: {
                    Image(systemName: "square.grid.3x3.fill")
                        .font(.title3)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)

                if currentIndex < items.count - 1 {
                    Button {
                        currentIndex += 1
                    } label: {
                        HStack {
                            Text("Tiếp")
                            Image(systemName: "chevron.right")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        showSubmitConfirm = true
                    } label: {
                        Text("Nộp bài")
                            .bold()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground))
        }
        .navigationTitle(deck.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Thoát") {
                    showExitConfirm = true
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Nộp bài") {
                    showSubmitConfirm = true
                }
                .bold()
            }
        }
    }

    private func optionButton(item: ActiveQuizItem, optIndex: Int) -> some View {
        let opt = item.displayOptions[optIndex]
        let isSelected = item.selectedDisplayIndex == optIndex
        let showReveal = config.instantFeedback && item.isAnswered
        let isCorrectOpt = optIndex == item.correctDisplayIndex

        let bgColor: Color
        let borderColor: Color
        let badgeBg: Color
        let badgeFg: Color

        if showReveal {
            if isCorrectOpt {
                bgColor = Color.green.opacity(0.14)
                borderColor = .green
                badgeBg = .green
                badgeFg = .white
            } else if isSelected {
                bgColor = Color.red.opacity(0.14)
                borderColor = .red
                badgeBg = .red
                badgeFg = .white
            } else {
                bgColor = Color(.secondarySystemGroupedBackground)
                borderColor = Color(.separator)
                badgeBg = Color(.tertiarySystemGroupedBackground)
                badgeFg = .primary
            }
        } else if isSelected {
            bgColor = Color.accentColor.opacity(0.14)
            borderColor = .accentColor
            badgeBg = .accentColor
            badgeFg = .white
        } else {
            bgColor = Color(.secondarySystemGroupedBackground)
            borderColor = Color(.separator)
            badgeBg = Color(.tertiarySystemGroupedBackground)
            badgeFg = .primary
        }

        return Button {
            selectOption(optIndex)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Text(opt.label)
                    .font(.subheadline.bold())
                    .frame(width: 32, height: 32)
                    .background(badgeBg)
                    .foregroundColor(badgeFg)
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 6) {
                    Text(opt.text.isEmpty ? "(Phương án trống)" : opt.text)
                        .font(.body)
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if let optImg = opt.imageFilename {
                        QuizImageThumbnail(filename: optImg, maxHeight: 130)
                    }
                }
                .padding(.top, 4)

                Spacer()

                if showReveal && isCorrectOpt {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .padding(.top, 6)
                } else if showReveal && isSelected && !isCorrectOpt {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.red)
                        .padding(.top, 6)
                }
            }
            .padding(12)
            .background(bgColor)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(borderColor, lineWidth: isSelected || (showReveal && isCorrectOpt) ? 1.8 : 0.7)
            )
        }
        .buttonStyle(.plain)
    }

    private var questionGridSheet: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                    ForEach(items.indices, id: \.self) { idx in
                        let item = items[idx]
                        let bg: Color = {
                            if config.instantFeedback && item.isAnswered {
                                return item.isCorrect ? .green : .red
                            }
                            if item.isAnswered {
                                return .accentColor
                            }
                            return Color(.secondarySystemGroupedBackground)
                        }()

                        Button {
                            currentIndex = idx
                            showNavigatorSheet = false
                        } label: {
                            Text("\(idx + 1)")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(bg)
                                .foregroundColor(item.isAnswered ? .white : .primary)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(idx == currentIndex ? Color.primary : Color.clear, lineWidth: 2)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationTitle("Danh sách câu hỏi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { showNavigatorSheet = false }
                }
            }
        }
    }

    private func selectOption(_ optIdx: Int) {
        if config.instantFeedback && items[currentIndex].isAnswered {
            return
        }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        items[currentIndex].selectedDisplayIndex = optIdx
    }

    private func startFreshSession() {
        items = ActiveQuizItem.buildItems(from: deck, config: config)
        currentIndex = 0
        elapsedSeconds = 0
        isFinished = false
    }

    private func startWrongRetry() {
        let wrongQuestions = items.filter { !$0.isCorrect }.map { $0.question }
        let tempDeck = QuizDeck(
            id: deck.id,
            title: "\(deck.title) (Ôn câu sai)",
            sourceFilename: deck.sourceFilename,
            sourceType: deck.sourceType,
            questions: wrongQuestions
        )
        var retryConfig = config
        retryConfig.useAllQuestions = true
        items = ActiveQuizItem.buildItems(from: tempDeck, config: retryConfig)
        currentIndex = 0
        elapsedSeconds = 0
        isFinished = false
    }

    private func finishQuiz() {
        guard !isFinished else { return }
        isFinished = true
        let correct = items.filter { $0.isCorrect }.count
        let record = QuizHistoryRecord(
            deckId: deck.id,
            deckTitle: deck.title,
            completedAt: Date(),
            correctCount: correct,
            totalCount: items.count,
            durationSeconds: elapsedSeconds
        )
        storage.addHistoryRecord(record)
    }

    private func formatClock(_ secs: Int) -> String {
        let m = secs / 60
        let s = secs % 60
        return String(format: "%02d:%02d", m, s)
    }
}
