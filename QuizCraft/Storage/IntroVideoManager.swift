import Foundation
import SwiftUI
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import UIKit

/// Hỗ trợ nhận tệp video từ PhotosPicker và sao chép trực tiếp sang thư mục tạm với đúng đuôi tệp (.mov / .mp4)
struct PickedVideoTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("intro_import_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: tempURL)
            try FileManager.default.copyItem(at: received.file, to: tempURL)
            return Self(url: tempURL)
        }
    }
}

@MainActor
final class IntroVideoManager: ObservableObject {
    static let shared = IntroVideoManager()
    static let hardMaxDuration: Double = 15.0

    private enum Keys {
        static let isEnabled = "quizcraft.intro.isEnabled"
        static let fillScreen = "quizcraft.intro.fillScreen"
        static let maxDuration = "quizcraft.intro.maxDuration"
        static let savedFilename = "quizcraft.intro.savedFilename"
    }

    @Published var isIntroEnabled: Bool {
        didSet { UserDefaults.standard.set(isIntroEnabled, forKey: Keys.isEnabled) }
    }

    @Published var fillScreen: Bool {
        didSet { UserDefaults.standard.set(fillScreen, forKey: Keys.fillScreen) }
    }

    /// Thời lượng phát tối đa (luôn bị giới hạn 1...15 giây)
    @Published var maxDurationSeconds: Double {
        didSet {
            let clamped = min(Self.hardMaxDuration, max(1.0, maxDurationSeconds))
            if clamped != maxDurationSeconds {
                maxDurationSeconds = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Keys.maxDuration)
        }
    }

    @Published private(set) var savedFilename: String?
    @Published private(set) var originalVideoDuration: Double?
    @Published private(set) var thumbnailImage: UIImage?

    private let fileManager = FileManager.default

    private var introDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("QuizCraftData/intro", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    var savedVideoURL: URL? {
        guard let name = savedFilename else { return nil }
        let url = introDirectory.appendingPathComponent(name)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    var hasVideo: Bool {
        savedVideoURL != nil
    }

    var shouldPlayOnLaunch: Bool {
        isIntroEnabled && savedVideoURL != nil
    }

    var effectivePlayDuration: Double {
        let limit = min(Self.hardMaxDuration, max(1.0, maxDurationSeconds))
        if let orig = originalVideoDuration, orig > 0 {
            return min(orig, limit)
        }
        return limit
    }

    init() {
        let defaults = UserDefaults.standard
        self.isIntroEnabled = defaults.bool(forKey: Keys.isEnabled)
        if defaults.object(forKey: Keys.fillScreen) == nil {
            self.fillScreen = true
        } else {
            self.fillScreen = defaults.bool(forKey: Keys.fillScreen)
        }
        let storedDur = defaults.double(forKey: Keys.maxDuration)
        self.maxDurationSeconds = storedDur > 0 ? min(Self.hardMaxDuration, storedDur) : Self.hardMaxDuration
        self.savedFilename = defaults.string(forKey: Keys.savedFilename)

        if savedVideoURL != nil {
            Task { await refreshMetadata() }
        } else if savedFilename != nil {
            savedFilename = nil
            defaults.removeObject(forKey: Keys.savedFilename)
        }
    }

    /// Lưu video từ URL tạm (PhotosPicker hoặc fileImporter) vào bộ nhớ nội bộ của ứng dụng
    func saveVideo(from sourceURL: URL, isSecurityScoped: Bool = false) async throws {
        let didAccess = isSecurityScoped ? sourceURL.startAccessingSecurityScopedResource() : false
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let rawExt = sourceURL.pathExtension.lowercased()
        let ext = ["mp4", "mov", "m4v"].contains(rawExt) ? rawExt : "mov"
        let newFilename = "intro_video.\(ext)"
        let destination = introDirectory.appendingPathComponent(newFilename)

        // Xóa video intro cũ nếu có
        if let oldName = savedFilename {
            let oldURL = introDirectory.appendingPathComponent(oldName)
            try? fileManager.removeItem(at: oldURL)
        }
        try? fileManager.removeItem(at: destination)

        try fileManager.copyItem(at: sourceURL, to: destination)

        // Dọn tệp tạm nếu đến từ temporaryDirectory
        if sourceURL.path.hasPrefix(fileManager.temporaryDirectory.path) {
            try? fileManager.removeItem(at: sourceURL)
        }

        savedFilename = newFilename
        UserDefaults.standard.set(newFilename, forKey: Keys.savedFilename)
        isIntroEnabled = true

        await refreshMetadata()
    }

    func removeVideo() {
        if let name = savedFilename {
            let url = introDirectory.appendingPathComponent(name)
            try? fileManager.removeItem(at: url)
        }
        savedFilename = nil
        originalVideoDuration = nil
        thumbnailImage = nil
        isIntroEnabled = false
        UserDefaults.standard.removeObject(forKey: Keys.savedFilename)
    }

    func refreshMetadata() async {
        guard let url = savedVideoURL else {
            originalVideoDuration = nil
            thumbnailImage = nil
            return
        }

        let asset = AVURLAsset(url: url)
        if let duration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(duration)
            if seconds.isFinite && seconds > 0 {
                originalVideoDuration = seconds
            }
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 600, height: 600)
        let time = CMTime(seconds: 0.5, preferredTimescale: 600)

        let thumb: UIImage? = await Task.detached(priority: .utility) {
            if let cgImg = try? generator.copyCGImage(at: time, actualTime: nil) {
                return UIImage(cgImage: cgImg)
            }
            if let cgImg = try? generator.copyCGImage(at: .zero, actualTime: nil) {
                return UIImage(cgImage: cgImg)
            }
            return nil
        }.value

        self.thumbnailImage = thumb
    }
}
