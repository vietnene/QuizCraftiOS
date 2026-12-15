import SwiftUI

@main
struct QuizCraftApp: App {
    @StateObject private var storage = QuizStorage.shared

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(storage)
        }
    }
}
