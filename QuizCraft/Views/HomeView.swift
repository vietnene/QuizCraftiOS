import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var storage: QuizStorage

    @State private var showFileImporter = false
    @State private var isImporting = false
    @State private var importErrorMessage: String? = nil
    @State private var newlyImportedDeckId: UUID? = nil
    @State private var showImportReport = false
    @State private var navigationPath = NavigationPath()

    private static var supportedTypes: [UTType] {
        var types: [UTType] = [.pdf, .plainText]
        if let docx = UTType(filenameExtension: "docx") {
            types.append(docx)
        }
        return types
    }

    var body: some View {
        TabView {
            libraryTab
                .tabItem {
                    Label("Kho đề thi", systemImage: "books.vertical.fill")
                }

            historyTab
                .tabItem {
                    Label("Lịch sử", systemImage: "clock.arrow.circlepath")
                }

            SettingsView()
                .tabItem {
                    Label("Cài đặt", systemImage: "gearshape.fill")
                }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: Self.supportedTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    handleImport(url: url)
                }
            case .failure(let error):
                importErrorMessage = error.localizedDescription
            }
        }
        .onOpenURL { url in
            handleImport(url: url)
        }
        .overlay {
            if isImporting {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView()
                            .scaleEffect(1.3)
                        Text("Đang đọc & chuẩn hóa tệp...")
                            .font(.headline)
                        Text("Trích xuất câu hỏi, hình ảnh và đáp án")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(24)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
            }
        }
        .sheet(isPresented: $showImportReport) {
            if let id = newlyImportedDeckId,
               let idx = storage.decks.firstIndex(where: { $0.id == id }) {
                ImportReportSheet(
                    deck: $storage.decks[idx],
                    onSave: { updated in
                        storage.updateDeck(updated)
                    },
                    onOpenDeck: {
                        navigationPath.append(id)
                    }
                )
            }
        }
        .alert("Lỗi nhập tệp", isPresented: Binding(
            get: { importErrorMessage != nil },
            set: { if !$0 { importErrorMessage = nil } }
        )) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(importErrorMessage ?? "")
        }
    }

    private var libraryTab: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if storage.decks.isEmpty {
                    emptyLibraryView
                } else {
                    List {
                        Section {
                            Button {
                                showFileImporter = true
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "doc.badge.plus")
                                        .font(.title2)
                                        .foregroundColor(.white)
                                        .frame(width: 44, height: 44)
                                        .background(Color.accentColor)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Nhập đề từ Word (.docx) hoặc PDF")
                                            .font(.headline)
                                            .foregroundColor(.primary)
                                        Text("Tự chuẩn hóa, giữ hình ảnh, lọc đáp án & báo lỗi")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundColor(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }

                        Section("Bộ đề đã chuẩn hóa (\(storage.decks.count))") {
                            ForEach(storage.decks) { deck in
                                NavigationLink(value: deck.id) {
                                    deckRow(deck)
                                }
                            }
                            .onDelete { offsets in
                                for idx in offsets {
                                    storage.deleteDeck(storage.decks[idx])
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("QuizCraft")
            .navigationDestination(for: UUID.self) { deckId in
                DeckDetailView(deckId: deckId)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Nhập tệp", systemImage: "plus.circle.fill")
                            .font(.headline)
                    }
                }
            }
        }
    }

    private var emptyLibraryView: some View {
        VStack(spacing: 18) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 62))
                .foregroundColor(.accentColor)

            Text("Chưa có bộ đề nào")
                .font(.title2.bold())

            Text("Nhập file Word (.docx) hoặc PDF bất kỳ — kể cả file có hình ảnh, file bị lỗi định dạng HA/TA/DA hay lỗi font TCVN3. Ứng dụng sẽ tự động chuẩn hóa về 1 dạng trắc nghiệm duy nhất để bạn ôn thi như Azota.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                showFileImporter = true
            } label: {
                Label("Chọn file Word / PDF ngay", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 6)
        }
        .padding()
    }

    private func deckRow(_ deck: QuizDeck) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(deck.title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Text(deck.sourceType)
                    .font(.caption2.bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(deck.sourceType == "PDF" ? Color.red.opacity(0.14) : Color.blue.opacity(0.14))
                    .foregroundColor(deck.sourceType == "PDF" ? .red : .blue)
                    .clipShape(Capsule())
            }

            HStack(spacing: 12) {
                Label("\(deck.questions.count) câu", systemImage: "list.bullet")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if deck.imageQuestionCount > 0 {
                    Label("\(deck.imageQuestionCount) ảnh", systemImage: "photo")
                        .font(.caption)
                        .foregroundColor(.purple)
                }

                if deck.defaultedToACount > 0 {
                    Label("\(deck.defaultedToACount) mặc định A", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.bold())
                        .foregroundColor(.orange)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var historyTab: some View {
        NavigationStack {
            Group {
                if storage.history.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "chart.bar.doc.horizontal")
                            .font(.system(size: 52))
                            .foregroundColor(.secondary)
                        Text("Chưa có lịch sử làm bài")
                            .font(.headline)
                        Text("Hoàn thành một bài kiểm tra để xem điểm số và tiến độ ôn tập tại đây.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                } else {
                    List {
                        ForEach(storage.history) { rec in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(rec.deckTitle)
                                        .font(.headline)
                                        .lineLimit(1)
                                    Text("\(rec.correctCount)/\(rec.totalCount) câu đúng • \(formatDuration(rec.durationSeconds))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Text(rec.completedAt, style: .date)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(String(format: "%.1f đ", rec.scoreOutOf10))
                                    .font(.title3.bold())
                                    .foregroundColor(rec.scoreOutOf10 >= 8 ? .green : (rec.scoreOutOf10 >= 5 ? .orange : .red))
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Lịch sử làm bài")
        }
    }

    private func handleImport(url: URL) {
        isImporting = true
        Task {
            do {
                let deck = try await DocumentImporter.importFile(from: url)
                await MainActor.run {
                    storage.addDeck(deck)
                    isImporting = false
                    newlyImportedDeckId = deck.id
                    showImportReport = true
                }
            } catch {
                await MainActor.run {
                    isImporting = false
                    importErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func formatDuration(_ secs: Int) -> String {
        let m = secs / 60
        let s = secs % 60
        return "\(m)p \(s)s"
    }
}
