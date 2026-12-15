import SwiftUI

struct DeckDetailView: View {
    let deckId: UUID

    @EnvironmentObject var storage: QuizStorage

    enum QuestionFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case needsReview = "Cần kiểm tra"
        case withImages = "Có hình ảnh"

        var id: String { rawValue }
    }

    @State private var filter: QuestionFilter = .all
    @State private var searchText: String = ""
    @State private var showQuizSetup: Bool = false
    @State private var activeSessionConfig: QuizSessionConfig? = nil
    @State private var showBulkSheet: Bool = false
    @State private var editingQuestionPair: (index: Int, question: QuizQuestion)? = nil
    @State private var showEditTitleAlert: Bool = false
    @State private var draftTitle: String = ""

    private var deckBinding: Binding<QuizDeck>? {
        guard let idx = storage.decks.firstIndex(where: { $0.id == deckId }) else {
            return nil
        }
        return $storage.decks[idx]
    }

    private var currentDeck: QuizDeck? {
        storage.decks.first(where: { $0.id == deckId })
    }

    private let letters = ["A", "B", "C", "D", "E", "F"]

    var body: some View {
        Group {
            if let deck = currentDeck {
                mainContent(deck: deck)
            } else {
                Text("Không tìm thấy đề thi.")
                    .foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder
    private func mainContent(deck: QuizDeck) -> some View {
        let filteredQuestions = computeFiltered(deck: deck)

        ScrollView {
            VStack(spacing: 14) {
                // Header Summary & Primary Start CTA
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(deck.sourceType, systemImage: deck.sourceType == "PDF" ? "doc.richtext" : "doc.text")
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.14))
                            .foregroundColor(.accentColor)
                            .clipShape(Capsule())

                        Text("\(deck.questions.count) câu")
                            .font(.caption.bold())
                            .foregroundColor(.secondary)

                        if deck.imageQuestionCount > 0 {
                            Label("\(deck.imageQuestionCount) ảnh", systemImage: "photo")
                                .font(.caption.bold())
                                .foregroundColor(.purple)
                        }

                        Spacer()
                    }

                    Button {
                        showQuizSetup = true
                    } label: {
                        Label("Bắt đầu làm bài kiểm tra", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(deck.questions.filter { $0.options.count >= 2 }.isEmpty)

                    HStack(spacing: 10) {
                        Button {
                            showBulkSheet = true
                        } label: {
                            Label("Chỉnh hàng loạt A/B/C/D", systemImage: "slider.horizontal.3")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)

                        ShareLink(
                            item: storage.exportStandardizedText(for: deck),
                            subject: Text(deck.title)
                        ) {
                            Label("Xuất chuẩn hóa", systemImage: "square.and.arrow.up")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Mandatory Warning Banner when questions defaulted to A
                if deck.defaultedToACount > 0 {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Có \(deck.defaultedToACount) câu chưa rõ đáp án → đang mặc định là A")
                                .font(.subheadline.bold())
                                .foregroundColor(.orange)
                            Text("Bạn có thể chạm trực tiếp nút A/B/C/D trên từng câu hoặc bấm \"Chỉnh hàng loạt\" để đặt đáp án mặc định.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .padding()
                    .background(Color.orange.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.orange.opacity(0.4), lineWidth: 1)
                    )
                }

                // Filter bar
                Picker("Bộ lọc", selection: $filter) {
                    Text("Tất cả (\(deck.questions.count))").tag(QuestionFilter.all)
                    Text("Cần ktra (\(deck.needsReviewCount))").tag(QuestionFilter.needsReview)
                    Text("Có ảnh (\(deck.imageQuestionCount))").tag(QuestionFilter.withImages)
                }
                .pickerStyle(.segmented)

                // Question list
                if filteredQuestions.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.title)
                            .foregroundColor(.secondary)
                        Text("Không có câu hỏi nào phù hợp bộ lọc.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 40)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredQuestions, id: \.1.id) { originalIdx, q in
                            questionCard(deck: deck, index: originalIdx, question: q)
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(deck.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Tìm câu hỏi hoặc đáp án...")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        showBulkSheet = true
                    } label: {
                        Label("Chỉnh đáp án hàng loạt A/B/C/D", systemImage: "slider.horizontal.3")
                    }
                    Button {
                        draftTitle = deck.title
                        showEditTitleAlert = true
                    } label: {
                        Label("Đổi tên bộ đề", systemImage: "pencil")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showQuizSetup) {
            QuizSetupSheet(deck: deck) { cfg in
                activeSessionConfig = cfg
            }
        }
        .sheet(isPresented: $showBulkSheet) {
            if let binding = deckBinding {
                BulkAnswerSheet(deck: binding) { updated in
                    storage.updateDeck(updated)
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { editingQuestionPair != nil },
            set: { if !$0 { editingQuestionPair = nil } }
        )) {
            if let pair = editingQuestionPair {
                QuestionEditorSheet(question: pair.question, questionIndex: pair.index) { updatedQ in
                    var updatedDeck = deck
                    if pair.index < updatedDeck.questions.count {
                        updatedDeck.questions[pair.index] = updatedQ
                        storage.updateDeck(updatedDeck)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { activeSessionConfig != nil },
            set: { if !$0 { activeSessionConfig = nil } }
        )) {
            if let cfg = activeSessionConfig {
                QuizRunnerView(deck: deck, config: cfg)
            }
        }
        .alert("Đổi tên bộ đề", isPresented: $showEditTitleAlert) {
            TextField("Tên bộ đề", text: $draftTitle)
            Button("Hủy", role: .cancel) {}
            Button("Lưu") {
                let clean = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    var updated = deck
                    updated.title = clean
                    storage.updateDeck(updated)
                }
            }
        }
    }

    private func computeFiltered(deck: QuizDeck) -> [(Int, QuizQuestion)] {
        let indexed = deck.questions.enumerated().map { ($0.offset, $0.element) }
        let byFilter: [(Int, QuizQuestion)]
        switch filter {
        case .all:
            byFilter = indexed
        case .needsReview:
            byFilter = indexed.filter { $0.1.needsReview || $0.1.detectionMethod == .defaultedToA }
        case .withImages:
            byFilter = indexed.filter { !$0.1.imageFilenames.isEmpty || $0.1.options.contains { $0.imageFilename != nil } }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return byFilter }
        return byFilter.filter { _, q in
            q.prompt.lowercased().contains(query) || q.options.contains { $0.text.lowercased().contains(query) }
        }
    }

    private func questionCard(deck: QuizDeck, index: Int, question: QuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Card top bar
            HStack(spacing: 8) {
                Text("Câu \(index + 1)")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundColor(.accentColor)
                    .clipShape(Capsule())

                Text(question.detectionMethod.displayName)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(question.detectionMethod == .defaultedToA ? Color.orange.opacity(0.18) : Color.green.opacity(0.14))
                    .foregroundColor(question.detectionMethod == .defaultedToA ? .orange : .green)
                    .clipShape(Capsule())

                Spacer()

                Button {
                    editingQuestionPair = (index, question)
                } label: {
                    Image(systemName: "pencil.circle.fill")
                        .font(.title3)
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
            }

            if let warn = question.warningMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.caption)
                    Text(warn)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            Text(question.prompt)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(question.imageFilenames, id: \.self) { img in
                QuizImageThumbnail(filename: img, maxHeight: 200)
            }

            // Options list
            VStack(spacing: 6) {
                ForEach(question.options.indices, id: \.self) { optIdx in
                    let opt = question.options[optIdx]
                    let isCorrect = optIdx == question.correctOptionIndex

                    Button {
                        quickSetAnswer(deck: deck, questionIndex: index, answerIndex: optIdx)
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(opt.label).")
                                .font(.subheadline.bold())
                                .foregroundColor(isCorrect ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(opt.text.isEmpty ? "(Trống)" : opt.text)
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                                    .multilineTextAlignment(.leading)
                                if let optImg = opt.imageFilename {
                                    QuizImageThumbnail(filename: optImg, maxHeight: 110)
                                }
                            }
                            Spacer()
                            if isCorrect {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                        .padding(9)
                        .background(isCorrect ? Color.green.opacity(0.12) : Color(.tertiarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isCorrect ? Color.green.opacity(0.6) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let exp = question.explanation, !exp.isEmpty {
                Text(exp)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.yellow.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func quickSetAnswer(deck: QuizDeck, questionIndex: Int, answerIndex: Int) {
        var updated = deck
        guard questionIndex < updated.questions.count else { return }
        updated.questions[questionIndex].correctOptionIndex = answerIndex
        updated.questions[questionIndex].detectionMethod = .manualEdit
        updated.questions[questionIndex].needsReview = false
        updated.questions[questionIndex].warningMessage = nil
        storage.updateDeck(updated)
    }
}
