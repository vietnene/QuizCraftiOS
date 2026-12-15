import SwiftUI

struct QuizResultView: View {
    let deckTitle: String
    let items: [ActiveQuizItem]
    let durationSeconds: Int
    var onRetryWrongOnly: () -> Void
    var onRetakeShuffled: () -> Void
    var onFinish: () -> Void

    enum ReviewFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case wrong = "Câu sai"
        case correct = "Câu đúng"

        var id: String { rawValue }
    }

    @State private var filter: ReviewFilter = .all

    private var correctCount: Int {
        items.filter { $0.isCorrect }.count
    }

    private var wrongCount: Int {
        items.count - correctCount
    }

    private var score10: Double {
        guard !items.isEmpty else { return 0 }
        return (Double(correctCount) / Double(items.count)) * 10.0
    }

    private var filteredItems: [(Int, ActiveQuizItem)] {
        let indexed = items.enumerated().map { ($0.offset, $0.element) }
        switch filter {
        case .all: return indexed
        case .wrong: return indexed.filter { !$0.1.isCorrect }
        case .correct: return indexed.filter { $0.1.isCorrect }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // Score Header Card
                VStack(spacing: 14) {
                    Text(deckTitle)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)

                    ZStack {
                        Circle()
                            .stroke(Color(.systemGray5), lineWidth: 14)
                        Circle()
                            .trim(from: 0, to: CGFloat(score10 / 10.0))
                            .stroke(scoreColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 2) {
                            Text(String(format: "%.2f", score10))
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .foregroundColor(scoreColor)
                            Text("Thang điểm 10")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(width: 150, height: 150)

                    HStack(spacing: 24) {
                        metricBadge(title: "Đúng", value: "\(correctCount)", color: .green)
                        metricBadge(title: "Sai / Bỏ trống", value: "\(wrongCount)", color: .red)
                        metricBadge(title: "Thời gian", value: formatTime(durationSeconds), color: .accentColor)
                    }

                    VStack(spacing: 10) {
                        if wrongCount > 0 {
                            Button {
                                onRetryWrongOnly()
                            } label: {
                                Label("Ôn lại \(wrongCount) câu làm sai", systemImage: "arrow.counterclockwise.circle.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                        }

                        HStack(spacing: 10) {
                            Button {
                                onRetakeShuffled()
                            } label: {
                                Label("Làm lại (trộn mới)", systemImage: "shuffle")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                onFinish()
                            } label: {
                                Text("Về kho đề")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding()
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18))

                // Filter bar
                Picker("Lọc kết quả", selection: $filter) {
                    ForEach(ReviewFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)

                // Detailed answers list
                LazyVStack(spacing: 12) {
                    ForEach(filteredItems, id: \.1.id) { idx, item in
                        reviewCard(number: idx + 1, item: item)
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Kết quả bài làm")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Xong") { onFinish() }
                    .bold()
            }
        }
    }

    private var scoreColor: Color {
        if score10 >= 8.0 { return .green }
        if score10 >= 5.0 { return .orange }
        return .red
    }

    private func metricBadge(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.bold())
                .foregroundColor(color)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func reviewCard(number: Int, item: ActiveQuizItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Câu \(number)")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(item.isCorrect ? Color.green.opacity(0.16) : Color.red.opacity(0.16))
                    .foregroundColor(item.isCorrect ? .green : .red)
                    .clipShape(Capsule())

                Spacer()

                Label(
                    item.isCorrect ? "Chính xác" : (item.selectedDisplayIndex == nil ? "Chưa trả lời" : "Chưa đúng"),
                    systemImage: item.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill"
                )
                .font(.caption.bold())
                .foregroundColor(item.isCorrect ? .green : .red)
            }

            Text(item.question.prompt)
                .font(.body)

            ForEach(item.question.imageFilenames, id: \.self) { img in
                QuizImageThumbnail(filename: img, maxHeight: 180)
            }

            VStack(spacing: 6) {
                ForEach(item.displayOptions.indices, id: \.self) { optIdx in
                    let opt = item.displayOptions[optIdx]
                    let isRight = optIdx == item.correctDisplayIndex
                    let isChosen = optIdx == item.selectedDisplayIndex

                    HStack(alignment: .top, spacing: 8) {
                        Text("\(opt.label).")
                            .font(.subheadline.bold())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(opt.text)
                                .font(.subheadline)
                            if let optImg = opt.imageFilename {
                                QuizImageThumbnail(filename: optImg, maxHeight: 110)
                            }
                        }
                        Spacer()
                        if isRight {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                        } else if isChosen {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.red)
                        }
                    }
                    .padding(10)
                    .background(
                        isRight ? Color.green.opacity(0.14)
                        : (isChosen ? Color.red.opacity(0.14) : Color(.tertiarySystemGroupedBackground))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }

            if let exp = item.question.explanation, !exp.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "lightbulb.fill")
                        .foregroundColor(.yellow)
                    Text(exp)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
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

    private func formatTime(_ secs: Int) -> String {
        let m = secs / 60
        let s = secs % 60
        return String(format: "%02d:%02d", m, s)
    }
}
