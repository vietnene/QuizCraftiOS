import SwiftUI
import UIKit

struct QuizImageThumbnail: View {
    let filename: String
    var maxHeight: CGFloat = 220

    @EnvironmentObject var storage: QuizStorage
    @State private var showFullScreen = false

    var body: some View {
        if let uiImage = storage.loadImage(named: filename) {
            Button {
                showFullScreen = true
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: maxHeight)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color(.separator), lineWidth: 0.5)
                        )

                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption2.bold())
                        .foregroundColor(.white)
                        .padding(6)
                        .background(Color.black.opacity(0.55))
                        .clipShape(Circle())
                        .padding(8)
                }
            }
            .buttonStyle(.plain)
            .fullScreenCover(isPresented: $showFullScreen) {
                FullScreenZoomableImage(image: uiImage)
            }
        }
    }
}

struct FullScreenZoomableImage: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            NativePhotoZoomView(image: image)
                .ignoresSafeArea()

            Button {
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "xmark")
                        .font(.subheadline.bold())
                    Text("Đóng")
                        .font(.subheadline.bold())
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial.opacity(0.9), in: Capsule())
                .overlay(
                    Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                )
            }
            .padding(.top, 12)
            .padding(.trailing, 16)
        }
        .statusBarHidden(false)
    }
}

/// UIKit UIScrollView chuẩn iOS Photos:
/// - Phóng to/thu nhỏ 2 ngón mượt mà theo đúng tâm điểm đặt ngón tay
/// - Kéo pan tự do mọi hướng có quán tính tự nhiên, không bị kẹt góc
/// - Tự căn giữa ảnh khi thu nhỏ và không phóng to khoảng đen thừa
/// - Chạm đúp (double-tap) để zoom ngay tại điểm chạm hoặc thu về vừa màn hình
private struct NativePhotoZoomView: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> PhotoZoomScrollView {
        let scrollView = PhotoZoomScrollView()
        scrollView.setImage(image)
        return scrollView
    }

    func updateUIView(_ uiView: PhotoZoomScrollView, context: Context) {
        if uiView.currentImage !== image {
            uiView.setImage(image)
        }
    }
}

private final class PhotoZoomScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    private var lastLayoutBoundsSize: CGSize = .zero
    private(set) var currentImage: UIImage?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        delegate = self
        backgroundColor = .black
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        decelerationRate = .fast
        contentInsetAdjustmentBehavior = .never

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    func setImage(_ image: UIImage) {
        currentImage = image
        imageView.image = image
        lastLayoutBoundsSize = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }

        if bounds.size != lastLayoutBoundsSize {
            lastLayoutBoundsSize = bounds.size
            configureLayoutForCurrentBounds()
        } else {
            centerImageIfNeeded()
        }
    }

    private func configureLayoutForCurrentBounds() {
        guard let img = imageView.image, img.size.width > 0, img.size.height > 0 else { return }

        // Tính kích thước gốc của ảnh vừa khít màn hình (aspectFit) để không zoom cả viền đen
        let widthRatio = bounds.width / img.size.width
        let heightRatio = bounds.height / img.size.height
        let fitScale = min(widthRatio, heightRatio)

        let fittedWidth = img.size.width * fitScale
        let fittedHeight = img.size.height * fitScale

        zoomScale = 1.0
        minimumZoomScale = 1.0
        maximumZoomScale = 6.0

        imageView.frame = CGRect(x: 0, y: 0, width: fittedWidth, height: fittedHeight)
        contentSize = imageView.frame.size
        centerImageIfNeeded()
    }

    private func centerImageIfNeeded() {
        let boundsSize = bounds.size
        let contentFrame = imageView.frame

        let horizontalInset = max(0, (boundsSize.width - contentFrame.width) * 0.5)
        let verticalInset = max(0, (boundsSize.height - contentFrame.height) * 0.5)

        contentInset = UIEdgeInsets(
            top: verticalInset,
            left: horizontalInset,
            bottom: verticalInset,
            right: horizontalInset
        )
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImageIfNeeded()
    }

    // MARK: - Double Tap Zoom tại đúng điểm chạm

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale + 0.05 {
            setZoomScale(minimumZoomScale, animated: true)
        } else {
            let pointInImage = gesture.location(in: imageView)
            let targetScale: CGFloat = 2.8
            let width = bounds.width / targetScale
            let height = bounds.height / targetScale
            let zoomRect = CGRect(
                x: pointInImage.x - width * 0.5,
                y: pointInImage.y - height * 0.5,
                width: width,
                height: height
            )
            zoom(to: zoomRect, animated: true)
        }
    }
}
