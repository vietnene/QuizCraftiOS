import SwiftUI

struct ImportReportSheet: View {
    @Binding var deck: QuizDeck
    var onSave: (QuizDeck) -> Void
    var onOpenDeck: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showBulkEdit = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Header Summary Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: deck.defaultedToACount > 0 ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                                .font(.largeTitle)
                                .foregroundColor(deck.defaultedToACount > 0 ? .orange : .green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Đã chuẩn hóa tệp thành công")
                                    .font(.headline)
                                Text(deck.sourceFilename)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        Divider()

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            statTile(title: "Tổng câu hỏi", value: "\(deck.questions.count)", color: .accentColor)
                            statTile(title: "Câu có hình ảnh", value: "\(deck.imageQuestionCount)", color: .purple)
                            statTile(
                                title: "Nhận diện đáp án",
                                value: "\(deck.questions.count - deck.defaultedToACount)",
                                color: .green
                            )
                            statTile(
                                title: "Mặc định A ⚠️",
                                value: "\(deck.defaultedToACount)",
                                color: deck.defaultedToACount > 0 ? .orange : .secondary
                            )
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // Mandatory Alert Box if any question defaulted to A
                    if deck.defaultedToACount > 0 {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Báo cáo: Không tìm thấy đáp án đúng ở \(deck.defaultedToACount) câu", systemImage: "bell.badge.fill")
                                .font(.headline)
                                .foregroundColor(.orange)

                            Text("Những câu này không có chữ in đậm, tô màu, dấu X, dấu * hay dòng \"Đáp án đúng\". Hệ thống đã **mặc định đáp án đúng là A** theo yêu cầu của bạn.")
                                .font(.subheadline)
                                .foregroundColor(.primary)

                            Button {
                                showBulkEdit = true
                            } label: {
                                Label("Chỉnh đáp án hàng loạt (A / B / C / D)", systemImage: "slider.horizontal.3")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                        }
                        .padding()
                        .background(Color.orange.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(Color.orange.opacity(0.45), lineWidth: 1.2)
                        )
                    }

                    // Detailed Warnings Log
                    if !deck.importWarnings.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Chi tiết quá trình chuẩn hóa")
                                .font(.headline)
                            ForEach(deck.importWarnings, id: \.self) { warn in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "info.circle.fill")
                                        .foregroundColor(.accentColor)
                                        .padding(.top, 2)
                                    Text(warn)
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }

                    // Primary Actions
                    VStack(spacing: 10) {
                        Button {
                            dismiss()
                            onOpenDeck()
                        } label: {
                            Text("Mở đề để kiểm tra & làm bài")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Đóng") {
                            dismiss()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Báo cáo nhập đề")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showBulkEdit) {
                BulkAnswerSheet(deck: $deck, onSave: onSave)
            }
        }
    }

    private func statTile(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title2.bold())
                .foregroundColor(color)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
