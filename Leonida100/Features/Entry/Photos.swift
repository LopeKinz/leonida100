import SwiftUI
import UIKit

/// Photos of the place at the top of a screen, one per page. Tapping opens them full screen.
struct PhotoHero: View {
    let photos: [URL]
    let name: String
    @State private var page: Int? = 0
    @State private var isOpen = false

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(photos.indices, id: \.self) { index in
                    Button { isOpen = true } label: {
                        // The photo is wider than the page, so it must not decide the size.
                        Color.well
                            .overlay { RemotePhoto(url: photos[index]) }
                            .clipped()
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .containerRelativeFrame(.horizontal)
                    .frame(height: 300)
                    .accessibilityLabel(photos.count == 1 ? ui("Photo of %@", name) : ui("Photo %lld of %lld, %@", index + 1, photos.count, name))
                    .accessibilityHint("Opens full screen")
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .scrollDisabled(photos.count == 1)
        .frame(height: 300)
        .growsOnPull()
        .overlay { HeroScrim() }
        .overlay(alignment: .bottomTrailing) {
            if photos.count > 1 { PageCount(page: page ?? 0, count: photos.count).padding(.trailing, Space.margin).padding(.bottom, 34) }
        }
        .fullScreenCover(isPresented: $isOpen) { PhotoViewer(photos: photos, name: name, page: page ?? 0) }
    }
}

private struct PageCount: View {
    let page: Int
    let count: Int

    var body: some View {
        Text("\(page + 1) of \(count)")
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .floatingGlass(in: Capsule())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Photos full screen: swipe between them, pinch or double tap to zoom, close in thumb reach.
struct PhotoViewer: View {
    let photos: [URL]
    let name: String
    @State var page: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TabView(selection: $page) {
            ForEach(photos.indices, id: \.self) { ZoomablePhoto(url: photos[$0], name: name).tag($0) }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea()
        .background(Color.well.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            HStack {
                if photos.count > 1 { PageCount(page: page, count: photos.count) }
                Spacer()
                GlassButton(title: ui("Close"), symbol: "xmark", size: 54) { dismiss() }
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, 6)
        }
        .accessibilityAction(.escape) { dismiss() }
    }
}

private struct ZoomablePhoto: View {
    let url: URL
    let name: String
    @State private var image: UIImage?
    @State private var problem: String?
    @State private var tap = DoubleTap()

    var body: some View {
        ZStack {
            if let image {
                ZoomView(image: image, tap: tap)
                    .gesture(SpatialTapGesture(count: 2).onEnded { tap = DoubleTap(number: tap.number + 1, point: $0.location) })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Photo of \(name)")
                    .accessibilityAddTraits(.isImage)
            } else if let problem {
                EmptyHint(title: ui("No photo"), text: problem, symbol: "photo")
            } else {
                ProgressView().tint(.inkSecondary).accessibilityLabel("Loading")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            do { image = try await PhotoStore.shared.load(url) } catch { if !error.isCancellation { problem = error.plainMessage } }
        }
    }
}

private struct DoubleTap: Equatable {
    var number = 0
    var point = CGPoint.zero
}

/// The system's own zooming, which SwiftUI has no equivalent for.
private struct ZoomView: UIViewRepresentable {
    let image: UIImage
    let tap: DoubleTap

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView(), picture = context.coordinator.picture
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 4
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        picture.contentMode = .scaleAspectFit
        picture.frame = scroll.bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.addSubview(picture)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.picture.image !== image { coordinator.picture.image = image }
        guard coordinator.handled != tap.number else { return }
        coordinator.handled = tap.number
        let animated = !UIAccessibility.isReduceMotionEnabled
        if scroll.zoomScale > 1 {
            scroll.setZoomScale(1, animated: animated)
        } else {
            let width = scroll.bounds.width / 2.5, height = scroll.bounds.height / 2.5
            scroll.zoom(to: CGRect(x: tap.point.x - width / 2, y: tap.point.y - height / 2, width: width, height: height), animated: animated)
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let picture = UIImageView()
        var handled = 0

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    }
}
