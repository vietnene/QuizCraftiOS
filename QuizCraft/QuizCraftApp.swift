import SwiftUI

@main
struct QuizCraftApp: App {
    @StateObject private var storage = QuizStorage.shared
    @StateObject private var introManager = IntroVideoManager.shared
    @State private var showLaunchIntro: Bool = IntroVideoManager.shared.shouldPlayOnLaunch

    var body: some Scene {
        WindowGroup {
            ZStack {
                HomeView()
                    .environmentObject(storage)
                    .environmentObject(introManager)

                if showLaunchIntro, let videoURL = introManager.savedVideoURL {
                    IntroVideoOverlayView(
                        videoURL: videoURL,
                        maxDuration: introManager.maxDurationSeconds,
                        fillScreen: introManager.fillScreen
                    ) {
                        withAnimation(.easeOut(duration: 0.3)) {
                            showLaunchIntro = false
                        }
                    }
                    .transition(.opacity)
                    .zIndex(999)
                }
            }
        }
    }
}
