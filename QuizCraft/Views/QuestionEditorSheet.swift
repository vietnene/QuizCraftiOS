import SwiftUI

struct QuestionEditorSheet: View {
    @State var question: QuizQuestion
    let questionIndex: Int
    var onSave: (QuizQuestion) -> Void

    @Environment(\.dismiss) private var dismiss
    private let letters = ["A", "B", "C", "D", "E", "F"]

    var body: some View {
        NavigationStack {
            Form {
                if let warn = question.warningMessage {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text(warn)
                                .font(.subheadline)
                                .foregroundColor(.orange)
                        }
                    }
                }

                Section("Nội dung câu hỏi (Câu \(questionIndex + 1))") {
                    TextEditor(text: $question.prompt)
                        .frame(minHeight: 90)
                }

                if !question.imageFilenames.isEmpty {
                    Section("Hình ảnh đính kèm (\(question.imageFilenames.count))") {
                        ForEach(question.imageFilenames, id: \.self) { img in
                            VStack(alignment: .trailing, spacing: 6) {
                                QuizImageThumbnail(filename: img, maxHeight: 180)
                                Button(role: .destructive) {
                                    question.imageFilenames.removeAll { $0 == img }
                                } label: {
                                    Label("Xóa ảnh này", systemImage: "trash")
                                        .font(.caption)
                                }
                            }
                        }
                    }
                }

                Section("Các phương án trả lời (chạm vòng tròn để chọn đáp án đúng)") {
                    ForEach(question.options.indices, id: \.self) { idx in
                        let letter = idx < letters.count ? letters[idx] : "\(idx + 1)"
                        HStack(alignment: .top, spacing: 10) {
                            Button {
                                question.correctOptionIndex = idx
                                question.detectionMethod = .manualEdit
                            } label: {
                                Image(systemName: question.correctOptionIndex == idx ? "checkmark.circle.fill" : "circle")
                                    .font(.title2)
                                    .foregroundColor(question.correctOptionIndex == idx ? .green : .secondary)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Đáp án \(letter)")
                                    .font(.caption.bold())
                                    .foregroundColor(question.correctOptionIndex == idx ? .green : .secondary)
                                TextField("Nội dung đáp án \(letter)", text: $question.options[idx].text, axis: .vertical)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }
                    .onDelete { offsets in
                        question.options.remove(atOffsets: offsets)
                        relabelOptions()
                    }

                    if question.options.count < 6 {
                        Button {
                            let nextLabel = question.options.count < letters.count ? letters[question.options.count] : "\(question.options.count + 1)"
                            question.options.append(QuizOption(label: nextLabel, text: ""))
                        } label: {
                            Label("Thêm phương án", systemImage: "plus.circle.fill")
                        }
                    }
                }

                Section("Giải thích / Ghi chú (tùy chọn)") {
                    TextField(
                        "Nhập giải thích sau khi trả lời...",
                        text: Binding(
                            get: { question.explanation ?? "" },
                            set: { question.explanation = $0.isEmpty ? nil : $0 }
                        ),
                        axis: .vertical
                    )
                    .lineLimit(2...5)
                }

                Section("Trạng thái") {
                    Toggle("Đánh dấu cần kiểm tra lại", isOn: $question.needsReview)
                    HStack {
                        Text("Nguồn nhận diện")
                        Spacer()
                        Text(question.detectionMethod.displayName)
                            .foregroundColor(.secondary)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("Chỉnh sửa câu \(questionIndex + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        relabelOptions()
                        question.detectionMethod = .manualEdit
                        if !question.needsReview {
                            question.warningMessage = nil
                        }
                        onSave(question)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }

    private func relabelOptions() {
        for i in question.options.indices {
            question.options[i].label = i < letters.count ? letters[i] : "\(i + 1)"
        }
        if question.correctOptionIndex >= question.options.count {
            question.correctOptionIndex = max(0, question.options.count - 1)
        }
    }
}
