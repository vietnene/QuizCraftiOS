import SwiftUI
import AVFoundation

struct IntroVideoOverlayView: View {
    let videoURL: URL
    let maxDuration: Double
    let fillScreen: Bool
    let onFinish: () -> Void

    @StateObject private var controller = IntroPlayerController()

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            if let player = controller.player {
                FullscreenAVPlayerLayer(player: player, fillScreen: fillScreen)
                    .ignoresSafeArea()
            }

            // Nút Bỏ qua kèm đếm ngược giây còn lại
            Button {
                controller.stopAndFinish()
            } label: {
                HStack(spacing: 6) {
                    Text("Bỏ qua")
                        .font(.subheadline.weight(.semibold))
                    if controller.remainingSeconds > 0 {
                        Text("(\(controller.remainingSeconds)s)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white.opacity(0.85))
                    }
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.55), in: Capsule())
                .overlay(
                    Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                )
            }
            .padding(.top, 54)
            .padding(.trailing, 18)
        }
        .onAppear {
            let capped = min(IntroVideoManager.hardMaxDuration, max(1.0, maxDuration))
            controller.start(url: videoURL, maxDuration: capped, onFinish: onFinish)
        }
        .onDisappear {
            controller.cleanup()
        }
    }
}

@MainActor
private final class IntroPlayerController: ObservableObject {
    @Published var player: AVPlayer?
    @Published var remainingSeconds: Int = 15

    private var endObserver: NSObjectProtocol?
    private var failedObserver: NSObjectProtocol?
    private var countdownTask: Task<Void, Never>?
    private var onFinish: (() -> Void)?
    private var didFinish = false

    func start(url: URL, maxDuration: Double, onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
        self.didFinish = false
        self.remainingSeconds = Int(ceil(maxDuration))

        // Bật âm thanh đầy đủ kể cả khi iPhone đang gạt nút im lặng
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)

        let item = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.isMuted = false
        avPlayer.volume = 1.0
        avPlayer.actionAtItemEnd = .pause
        self.player = avPlayer

        // Tự kết thúc ngay khi video phát xong (nếu video ngắn hơn 15 giây)
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stopAndFinish()
            }
        }

        // Nếu video lỗi không phát được, tự đóng để không kẹt màn hình đen
        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.stopAndFinish()
            }
        }

        avPlayer.play()

        // Giới hạn thời gian phát cứng tối đa 15 giây + cập nhật đếm ngược mỗi giây
        countdownTask = Task { [weak self] in
            guard let self else { return }
            let startDate = Date()
            let totalLimit = maxDuration

            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(startDate)
                let left = totalLimit - elapsed
                if left <= 0 {
                    self.stopAndFinish()
                    return
                }
                self.remainingSeconds = max(1, Int(ceil(left)))

                // Bảo vệ: nếu sau 2.5 giây mà player item bị failed thì thoát ngay
                if elapsed > 2.5 && item.status == .failed {
                    self.stopAndFinish()
                    return
                }

                try? await Task.sleep(nanoseconds: 200_000_000) // 0.2s
            }
        }
    }

    func stopAndFinish() {
        guard !didFinish else { return }
        didFinish = true
        cleanup()
        onFinish?()
    }

    func cleanup() {
        countdownTask?.cancel()
        countdownTask = nil

        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        if let obs = failedObserver {
            NotificationCenter.default.removeObserver(obs)
            failedObserver = nil
        }

        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }
}

/// Hiển thị AVPlayerLayer sạch sẽ không có thanh điều khiển mặc định
private struct FullscreenAVPlayerLayer: UIViewRepresentable {
    let player: AVPlayer
    let fillScreen: Bool

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fillScreen ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        uiView.playerLayer.player = player
        uiView.playerLayer.videoGravity = fillScreen ? .resizeAspectFill : .resizeAspect
    }

    final class PlayerContainerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
