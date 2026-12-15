import Foundation
import UIKit

@MainActor
final class QuizStorage: ObservableObject {
    static let shared = QuizStorage()

    @Published var decks: [QuizDeck] = []
    @Published var history: [QuizHistoryRecord] = []

    private let fileManager = FileManager.default
    private let imageCache = NSCache<NSString, UIImage>()

    private var baseDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("QuizCraftData", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private var imagesDirectory: URL {
        let dir = baseDirectory.appendingPathComponent("images", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private var decksFileURL: URL {
        baseDirectory.appendingPathComponent("decks.json")
    }

    private var historyFileURL: URL {
        baseDirectory.appendingPathComponent("history.json")
    }

    init() {
        loadAll()
    }

    func loadAll() {
        if let data = try? Data(contentsOf: decksFileURL),
           let decoded = try? JSONDecoder().decode([QuizDeck].self, from: data) {
            self.decks = decoded
        }
        if let data = try? Data(contentsOf: historyFileURL),
           let decoded = try? JSONDecoder().decode([QuizHistoryRecord].self, from: data) {
            self.history = decoded
        }
    }

    func saveDecks() {
        if let data = try? JSONEncoder().encode(decks) {
            try? data.write(to: decksFileURL, options: [.atomic])
        }
    }

    func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: historyFileURL, options: [.atomic])
        }
    }

    func addDeck(_ deck: QuizDeck) {
        decks.insert(deck, at: 0)
        saveDecks()
    }

    func updateDeck(_ deck: QuizDeck) {
        if let idx = decks.firstIndex(where: { $0.id == deck.id }) {
            decks[idx] = deck
            saveDecks()
        }
    }

    func deleteDeck(_ deck: QuizDeck) {
        for q in deck.questions {
            for img in q.imageFilenames {
                deleteImage(named: img)
            }
            for opt in q.options {
                if let img = opt.imageFilename {
                    deleteImage(named: img)
                }
            }
        }
        decks.removeAll { $0.id == deck.id }
        saveDecks()
    }

    func addHistoryRecord(_ record: QuizHistoryRecord) {
        history.insert(record, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        saveHistory()
    }

    nonisolated static func saveImageDataToDisk(_ data: Data, preferredExtension: String = "png") -> String? {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("QuizCraftData/images", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let ext = preferredExtension.isEmpty ? "png" : preferredExtension.lowercased()
        let filename = "\(UUID().uuidString).\(ext)"
        let url = dir.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: [.atomic])
            return filename
        } catch {
            return nil
        }
    }

    func loadImage(named filename: String) -> UIImage? {
        if let cached = imageCache.object(forKey: filename as NSString) {
            return cached
        }
        let url = imagesDirectory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else {
            return nil
        }
        imageCache.setObject(img, forKey: filename as NSString)
        return img
    }

    func deleteImage(named filename: String) {
        imageCache.removeObject(forKey: filename as NSString)
        let url = imagesDirectory.appendingPathComponent(filename)
        try? fileManager.removeItem(at: url)
    }

    func exportStandardizedText(for deck: QuizDeck) -> String {
        var lines: [String] = []
        lines.append("=== \(deck.title) ===")
        lines.append("Tổng số câu: \(deck.questions.count) | Nguồn: \(deck.sourceFilename)")
        lines.append("")
        let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]
        for (i, q) in deck.questions.enumerated() {
            lines.append("Câu \(i + 1): \(q.prompt)")
            if !q.imageFilenames.isEmpty {
                lines.append("[Đính kèm \(q.imageFilenames.count) hình ảnh]")
            }
            for (oIdx, opt) in q.options.enumerated() {
                let letter = oIdx < letters.count ? letters[oIdx] : "\(oIdx + 1)"
                let mark = (oIdx == q.correctOptionIndex) ? "*" : ""
                lines.append("\(mark)\(letter). \(opt.text)")
            }
            lines.append("Đáp án đúng: \(q.correctLetter)")
            if let exp = q.explanation, !exp.isEmpty {
                lines.append("Ghi chú: \(exp)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
