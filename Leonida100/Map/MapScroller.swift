import SwiftUI
import UIKit

/// Invisible scroll view above the map: it supplies the native physics for moving and zooming,
/// the canvases below it only follow the camera it reports.
struct MapScroller: UIViewRepresentable {
    let model: MapModel

    func makeCoordinator() -> MapDriver { MapDriver(model: model) }
    func makeUIView(context: Context) -> UIScrollView { context.coordinator.view }
    func updateUIView(_ view: UIScrollView, context: Context) {}
    static func dismantleUIView(_ view: UIScrollView, coordinator: MapDriver) { coordinator.stop() }
}

/// Turns the scroll view into a camera and flies it to places.
@MainActor
final class MapDriver: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    fileprivate let view = ResizingScrollView()
    private let content = UIView(frame: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    private let model: MapModel
    private var flight: MapFlight?
    /// Time of the first frame.
    private var started: CFTimeInterval?
    private var link: CADisplayLink?
    /// Several values are being set; the camera is only right after the last one.
    private var isSetting = false
    private var holdStart: (y: CGFloat, zoom: Double, anchor: CGPoint) = (0, 0, .zero)

    init(model: MapModel) {
        self.model = model
        super.init()
        view.delegate = self
        view.addSubview(content)
        view.contentSize = content.bounds.size
        view.minimumZoomScale = Self.zoomScale(MapZoom.range.lowerBound)
        view.maximumZoomScale = Self.zoomScale(MapZoom.range.upperBound)
        view.bouncesZoom = false
        view.contentInsetAdjustmentBehavior = .never
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = false
        view.scrollsToTop = false
        view.backgroundColor = .clear
        view.accessibilityElementsHidden = true
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            view.topEdgeEffect.isHidden = true
            view.bottomEdgeEffect.isHidden = true
        }
        #endif
        view.resized = { [weak self] in self?.resize() }
        addGestures()
        model.driver = self
    }

    private static func zoomScale(_ zoom: Double) -> CGFloat { pow(2, zoom - 10) }

    // MARK: - Camera

    private var camera: MapCamera {
        let side = 1024 * Double(view.zoomScale)
        return MapCamera(x: (view.contentOffset.x + view.bounds.width / 2) / side, y: (view.contentOffset.y + view.bounds.height / 2) / side,
                         zoom: 10 + log2(Double(view.zoomScale)))
    }

    private func resize() {
        set(model.camera)
        model.resized(to: view.bounds.size)
    }

    private func set(_ camera: MapCamera) {
        let camera = camera.limited
        isSetting = true
        view.zoomScale = Self.zoomScale(camera.zoom)
        updateInsets()
        let side = camera.scale
        view.contentOffset = CGPoint(x: camera.x * side - view.bounds.width / 2, y: camera.y * side - view.bounds.height / 2)
        isSetting = false
        // The scroll view rounds to pixels; the exact values keep flights smooth.
        model.camera = camera
    }

    /// Scrolling ends where the middle of the screen reaches the edge of the useful map.
    private func updateInsets() {
        let side = 1024 * view.zoomScale, half = CGSize(width: view.bounds.width / 2, height: view.bounds.height / 2)
        let x = half.width - MapCamera.limitX.lowerBound * side, y = half.height - MapCamera.limitY.lowerBound * side
        view.contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    private func publish() {
        if !isSetting, view.bounds.width > 0 { model.camera = camera }
    }

    // MARK: - Flying

    func move(to target: MapCamera, animated: Bool) {
        stop()
        view.setContentOffset(view.contentOffset, animated: false)  // ends a running swing
        guard animated, !UIAccessibility.isReduceMotionEnabled, view.bounds.width > 0 else {
            set(target)
            model.settled()
            return
        }
        flight = MapFlight(from: model.camera, to: target.limited, size: view.bounds.size)
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let flight else { return stop() }
        let start = started ?? link.timestamp
        started = start
        let time = (link.targetTimestamp - start) / flight.duration
        set(flight.camera(at: time))
        if time >= 1 {
            stop()
            model.settled()
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
        flight = nil
        started = nil
    }

    /// The finger wins over a flight.
    private func takeOver() {
        stop()
        model.interrupted()
    }

    // MARK: - Scroll view

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { publish() }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard !isSetting else { return }
        updateInsets()
        publish()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { takeOver() }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { if !isSetting { takeOver() } }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) { if !willDecelerate { model.settled() } }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { model.settled() }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { if !isSetting { model.settled() } }

    // MARK: - Taps

    private func addGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        twice.numberOfTapsRequired = 2
        let twoFingers = UITapGestureRecognizer(target: self, action: #selector(tappedWithTwoFingers))
        twoFingers.numberOfTouchesRequired = 2
        // Tap, then hold and slide: zooming with the thumb of the hand that holds the phone.
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.numberOfTapsRequired = 1
        hold.minimumPressDuration = 0.15
        for gesture in [tap, twice, twoFingers, hold] { view.addGestureRecognizer(gesture) }
    }

    /// A single tap acts at once instead of waiting for a possible second one.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other is UITapGestureRecognizer || other is UILongPressGestureRecognizer
    }

    private func place(_ gesture: UIGestureRecognizer) -> CGPoint {
        let point = gesture.location(in: view)
        return CGPoint(x: point.x - view.bounds.minX, y: point.y - view.bounds.minY)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) { model.tap(at: place(gesture)) }
    @objc private func tappedTwice(_ gesture: UITapGestureRecognizer) { zoom(by: 1, around: place(gesture)) }
    @objc private func tappedWithTwoFingers(_ gesture: UITapGestureRecognizer) { zoom(by: -1, around: place(gesture)) }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            takeOver()
            holdStart = (place(gesture).y, model.camera.zoom, place(gesture))
        case .changed:
            set(model.camera.zoomed(to: holdStart.zoom + Double(place(gesture).y - holdStart.y) / 90, around: holdStart.anchor, in: view.bounds.size))
        case .ended, .cancelled:
            model.settled()
        default: break
        }
    }

    func zoom(by step: Double, around point: CGPoint) {
        move(to: model.camera.zoomed(to: model.camera.zoom + step, around: point, in: view.bounds.size), animated: true)
    }
}

/// Tells when it gets its size and when that changes (rotation, split view).
private final class ResizingScrollView: UIScrollView {
    var resized: (() -> Void)?
    private var known = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != known else { return }
        known = bounds.size
        resized?()
    }
}

/// A flight between two views of the map; far ones go up first and come down at the target.
struct MapFlight {
    let from: MapCamera
    let to: MapCamera
    let duration: Double
    /// How far the camera rises above the straight way, in zoom steps.
    private let rise: Double

    init(from: MapCamera, to: MapCamera, size: CGSize) {
        self.from = from
        self.to = to
        let distance = hypot(to.x - from.x, to.y - from.y) * min(from.scale, to.scale)
        let wanted = log2(max(1, distance / max(1, min(size.width, size.height))))
        rise = min(wanted, max(0, (from.zoom + to.zoom) / 2 - MapZoom.range.lowerBound))
        duration = min(0.8, 0.5 + 0.05 * (rise + abs(to.zoom - from.zoom)))
    }

    func camera(at time: Double) -> MapCamera {
        guard time < 1 else { return to }
        let ease = { (t: Double) in t * t * (3 - 2 * t) }
        let part = ease(max(0, time))
        var camera = MapCamera(x: 0, y: 0, zoom: from.zoom + (to.zoom - from.zoom) * part - rise * sin(.pi * part))
        // Without a rise the target moves in a straight, even line on the screen.
        let way: Double
        if rise > 0 {
            way = ease(part)
        } else if to.zoom >= from.zoom {
            way = 1 - (1 - part) * from.scale / camera.scale
        } else {
            way = part * to.scale / camera.scale
        }
        camera.x = from.x + (to.x - from.x) * way
        camera.y = from.y + (to.y - from.y) * way
        return camera
    }
}

extension MapCamera {
    /// Where the middle of the screen may go.
    static let limitX = 0.15...0.85
    static let limitY = 0.02...0.98

    var limited: MapCamera {
        MapCamera(x: min(Self.limitX.upperBound, max(Self.limitX.lowerBound, x)), y: min(Self.limitY.upperBound, max(Self.limitY.lowerBound, y)),
                  zoom: min(MapZoom.range.upperBound, max(MapZoom.range.lowerBound, zoom)))
    }

    /// Closer or further while the place under `point` stays where it is.
    func zoomed(to zoom: Double, around point: CGPoint, in size: CGSize) -> MapCamera {
        let place = map(point, in: size)
        var camera = self
        camera.zoom = min(MapZoom.range.upperBound, max(MapZoom.range.lowerBound, zoom))
        camera.x = place.x - (point.x - size.width / 2) / camera.scale
        camera.y = place.y - (point.y - size.height / 2) / camera.scale
        return camera
    }
}
