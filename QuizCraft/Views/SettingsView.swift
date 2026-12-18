import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var introManager: IntroVideoManager
    @EnvironmentObject var storage: QuizStorage

    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showFileVideoImporter: Bool = false
    @State private var isSavingVideo: Bool = false
    @State private var showPreviewIntro: Bool = false
    @State private var errorMessage: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $introManager.isIntroEnabled) {
                        Label("Phát Video Intro khi mở app", systemImage: "film.fill")
                    }
                    .disabled(!introManager.hasVideo)

                    if introManager.hasVideo {
                        VStack(alignment: .leading, spacing: 10) {
                            if let thumb = introManager.thumbnailImage {
                                Image(uiImage: thumb)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 150)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(alignment: .bottomLeading) {
                                        if let orig = introManager.originalVideoDuration {
                                            Text(videoDurationBadge(original: orig, limit: introManager.maxDurationSeconds))
                                                .font(.caption2.bold())
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color.black.opacity(0.65), in: Capsule())
                                                .padding(8)
                                        }
                                    }
                            }

                            Button {
                                showPreviewIntro = true
                            } label: {
                                Label("Xem thử Intro (đầy đủ âm thanh)", systemImage: "play.circle.fill")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.vertical, 4)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Thời lượng phát tối đa")
                                Spacer()
                                Text("\(Int(introManager.maxDurationSeconds)) giây")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.accentColor)
                            }
                            Slider(value: $introManager.maxDurationSeconds, in: 3...15, step: 1)
                        }

                        Toggle("Phóng lấp đầy màn hình", isOn: $introManager.fillScreen)
                    } else {
                        Text("Chưa chọn video Intro. Hãy chọn video từ thư viện Ảnh hoặc ứng dụng Tệp bên dưới.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } header: {
                    Text("Video Intro mở ứng dụng")
                } footer: {
                    Text("Video sẽ phát đầy đủ âm thanh (kể cả khi máy đang bật chế độ im lặng) và tự động kết thúc tối đa sau \(Int(introManager.maxDurationSeconds)) giây.")
                }

                Section("Chọn nguồn video Intro") {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .videos) {
                        HStack {
                            Label(
                                introManager.hasVideo ? "Đổi video từ Thư viện Ảnh" : "Chọn video từ Thư viện Ảnh",
                                systemImage: "photo.on.rectangle.angled"
                            )
                            Spacer()
                            if isSavingVideo {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSavingVideo)

                    Button {
                        showFileVideoImporter = true
                    } label: {
                        Label("Chọn video từ Tệp (.mp4, .mov)", systemImage: "folder")
                    }
                    .disabled(isSavingVideo)

                    if introManager.hasVideo {
                        Button(role: .destructive) {
                            introManager.removeVideo()
                        } label: {
                            Label("Xóa video Intro hiện tại", systemImage: "trash")
                        }
                    }
                }

                Section("Thống kê ứng dụng") {
                    HStack {
                        Text("Số bộ đề đã lưu")
                        Spacer()
                        Text("\(storage.decks.count)")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Số lần làm bài")
                        Spacer()
                        Text("\(storage.history.count)")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Phiên bản")
                        Spacer()
                        Text("1.1.0")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .onChange(of: selectedPhotoItem) { newItem in
                guard let newItem else { return }
                loadVideoFromPhotos(item: newItem)
            }
            .fileImporter(
                isPresented: $showFileVideoImporter,
                allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        importVideoFromFiles(url: url)
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .fullScreenCover(isPresented: $showPreviewIntro) {
                if let url = introManager.savedVideoURL {
                    IntroVideoOverlayView(
                        videoURL: url,
                        maxDuration: introManager.maxDurationSeconds,
                        fillScreen: introManager.fillScreen
                    ) {
                        showPreviewIntro = false
                    }
                }
            }
            .alert("Không thể lưu video Intro", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("Đóng", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func loadVideoFromPhotos(item: PhotosPickerItem) {
        isSavingVideo = true
        Task {
            defer {
                Task { @MainActor in
                    isSavingVideo = false
                    selectedPhotoItem = nil
                }
            }
            do {
                guard let transferable = try await item.loadTransferable(type: PickedVideoTransferable.self) else {
                    await MainActor.run {
                        errorMessage = "Không thể đọc tệp video từ thư viện Ảnh."
                    }
                    return
                }
                try await introManager.saveVideo(from: transferable.url, isSecurityScoped: false)
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func importVideoFromFiles(url: URL) {
        isSavingVideo = true
        Task {
            defer {
                Task { @MainActor in isSavingVideo = false }
            }
            do {
                try await introManager.saveVideo(from: url, isSecurityScoped: true)
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func videoDurationBadge(original: Double, limit: Double) -> String {
        let origSec = Int(round(original))
        let limitSec = Int(limit)
        if original > limit {
            return "Gốc \(origSec)s • Sẽ phát \(limitSec)s đầu"
        }
        return "Độ dài: \(origSec)s"
    }
}
