import LightCraftBridge
import SwiftUI
import UIKit

/// The photo, zoomed and panned by the system's scroll view. Tools draw over it in SwiftUI, in the same coordinates, and
/// get their touches from ``EditorModel/onTouch``.
struct LoupeView: UIViewRepresentable {
    let editor: EditorModel

    func makeUIView(context: Context) -> LoupeUIView { LoupeUIView(editor: editor) }

    func updateUIView(_ view: LoupeUIView, context: Context) {
        view.show(editor.picture, detail: editor.detail, photo: editor.photo)
        view.setToolInUse(editor.onTouch != nil)
        view.accessibilityValue = editor.failure
    }
}

final class LoupeUIView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let editor: EditorModel
    private let picture = UIImageView()
    private let detail = UIImageView()
    private var aspect: CGFloat = 0
    private var photo: UInt64?
    private var fitted = CGSize.zero
    private var settle: Task<Void, Never>?
    private var pencil: PencilGestures?
    private lazy var tool = ToolTouchRecognizer { [weak self] in self?.pass($0, $1, $2) }

    init(editor: EditorModel) {
        self.editor = editor
        super.init(frame: .zero)
        delegate = self
        backgroundColor = .clear
        clipsToBounds = true
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        maximumZoomScale = 16
        bouncesZoom = true
        for view in [picture, detail] {
            view.contentMode = .scaleToFill
            view.layer.magnificationFilter = .linear
        }
        addSubview(picture)
        picture.addSubview(detail)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered)))
        tool.delegate = self
        tool.isEnabled = false
        tool.cancelsTouchesInView = false
        addGestureRecognizer(tool)
        pencil = PencilGestures(editor.pencil, on: self)
        editor.onZoom = { [weak self] in self?.zoom($0) }

        isAccessibilityElement = true
        accessibilityIdentifier = "loupe"
        accessibilityLabel = String(localized: "Photo")
        accessibilityTraits = .image
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not in a storyboard") }

    func show(_ image: CGImage?, detail part: (image: CGImage, part: Part)?, photo: UInt64?) {
        if photo != self.photo {
            self.photo = photo
            zoomScale = 1
        }
        picture.image = image.map(UIImage.init(cgImage:))
        let newAspect = image.map { CGFloat($0.width) / CGFloat($0.height) } ?? aspect
        if abs(newAspect - aspect) > 0.002 {
            aspect = newAspect
            fitted = .zero
            setNeedsLayout()
        }
        detail.image = part.map { UIImage(cgImage: $0.image) }
        detail.isHidden = part == nil
        if let p = part?.part { place(p) }
    }

    /// A swipe to the right anywhere on the screen goes back since iPadOS 26. Here it paints, pans or moves a slider; the edge
    /// of the screen and the button still go back.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            var next = self.next
            while let responder = next, !(responder is UINavigationController) { next = responder.next }
            navigation = next as? UINavigationController
        }
        navigation?.interactiveContentPopGestureRecognizer?.isEnabled = window == nil
    }
    private weak var navigation: UINavigationController?

    func setToolInUse(_ on: Bool) {
        tool.isEnabled = on
        if !on { panGestureRecognizer.minimumNumberOfTouches = 1 }
        pinchGestureRecognizer?.cancelsTouchesInView = true
    }

    private func inLoupe(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - contentOffset.x, y: p.y - contentOffset.y) }

    /// Decides at each touch whether it is the tool's or pans.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gesture === tool, !tool.isTracking else { return true }
        let isPencil = touch.type == .pencil
        // (the second finger of a pan)
        if !isPencil, panGestureRecognizer.numberOfTouches > 0, panGestureRecognizer.minimumNumberOfTouches == 1 { return false }
        let takes = (isPencil || !editor.isDrawing || !PencilSettings.onlyPencilDraws) && editor.grabs?(inLoupe(touch.preciseLocation(in: self))) ?? true
        panGestureRecognizer.minimumNumberOfTouches = takes && !isPencil ? 2 : 1
        return takes
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if aspect > 0, bounds.width > 0 {
            var size = CGSize(width: bounds.width, height: bounds.width / aspect)
            if size.height > bounds.height { size = CGSize(width: bounds.height * aspect, height: bounds.height) }
            if size != fitted {
                fitted = size
                zoomScale = 1
                picture.frame = CGRect(origin: .zero, size: size)
                contentSize = size
            }
        }
        centre()
        report()
    }

    /// `detail` lies in the picture's own coordinates, so it zooms along until the next one comes.
    private func place(_ p: Part) {
        detail.frame = CGRect(x: p.x * fitted.width, y: p.y * fitted.height, width: p.width * fitted.width, height: p.height * fitted.height)
    }

    private func centre() {
        contentInset = UIEdgeInsets(
            top: max(0, (bounds.height - contentSize.height) / 2), left: max(0, (bounds.width - contentSize.width) / 2), bottom: 0, right: 0)
    }

    private func report() {
        let shown = picture.frame.offsetBy(dx: -contentOffset.x, dy: -contentOffset.y)
        if editor.frame != shown { editor.frame = shown }
        if editor.zoom != zoomScale { editor.zoom = zoomScale }
        let pixels = CGSize(width: (bounds.width * traitCollection.displayScale).rounded(), height: (bounds.height * traitCollection.displayScale).rounded())
        settle?.cancel()
        guard zoomScale > 1.01, shown.width > 0 else {
            editor.loupeChanged(pixels: pixels, visible: nil)
            return
        }
        // Only when the photo rests: while it moves, the last picture is drawn.
        settle = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard let self, !Task.isCancelled else { return }
            let seen = CGRect(origin: .zero, size: self.bounds.size).intersection(shown)
            guard !seen.isNull else { return }
            let part = Part(
                x: (seen.minX - shown.minX) / shown.width, y: (seen.minY - shown.minY) / shown.height,
                width: seen.width / shown.width, height: seen.height / shown.height)
            self.editor.loupeChanged(pixels: pixels, visible: part)
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centre(); report() }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { report() }

    /// The zoom at which one pixel of the photo is one of the screen, but never so little that nothing seems to happen.
    private var fullScale: CGFloat {
        let long = max(fitted.width, fitted.height) * traitCollection.displayScale
        return min(maximumZoomScale, max(2, (editor.map?.nativeLongEdge() ?? 0) / max(long, 1)))
    }

    /// By keyboard, around the middle.
    private func zoom(_ step: ZoomStep) {
        let to: CGFloat = switch step {
        case .fit: 1
        case .full: fullScale
        case .toggle: zoomScale < 1.01 ? fullScale : 1
        case .closer: min(zoomScale * 1.5, maximumZoomScale)
        case .wider: max(zoomScale / 1.5, 1)
        }
        setZoomScale(to, animated: true)
    }

    /// Between fitting and 100 %, around the finger.
    @objc private func toggleZoom(_ tap: UITapGestureRecognizer) {
        guard !tool.isEnabled || editor.grabs?(inLoupe(tap.location(in: self))) == false else { return }
        guard zoomScale < 1.01, editor.map != nil else { return setZoomScale(1, animated: true) }
        let scale = fullScale
        let at = tap.location(in: picture)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    @objc private func hovered(_ hover: UIHoverGestureRecognizer) {
        let p = hover.location(in: self)
        let on = hover.state == .began || hover.state == .changed
        if hover.zOffset > 0 { editor.pencil.showed(.hover) }
        editor.hover = on ? CGPoint(x: p.x - contentOffset.x, y: p.y - contentOffset.y) : nil
    }

    private func pass(_ phase: LoupeTouch.Phase, _ touch: UITouch, _ event: UIEvent?) {
        if touch.type == .pencil {
            // While it draws, the hand resting beside it does nothing.
            let isDown = phase == .began || phase == .moved
            if panGestureRecognizer.isEnabled == isDown { panGestureRecognizer.isEnabled = !isDown }
            if pinchGestureRecognizer?.isEnabled == isDown { pinchGestureRecognizer?.isEnabled = !isDown }
            pencil?.saw(touch)
        }
        let at = touch.preciseLocation(in: self)
        let predicted = event?.predictedTouches(for: touch) ?? []
        let seen = event?.coalescedTouches(for: touch) ?? [touch]
        editor.onTouch?(
            LoupeTouch(
                phase: phase, location: CGPoint(x: at.x - contentOffset.x, y: at.y - contentOffset.y),
                samples: seen.map(sample), predicted: predicted.map(sample), isPencil: touch.type == .pencil))
    }

    private func sample(_ touch: UITouch) -> LoupeTouch.Sample {
        let p = touch.preciseLocation(in: self)
        let pencil = touch.type == .pencil
        return LoupeTouch.Sample(
            position: editor.onPicture(CGPoint(x: p.x - contentOffset.x, y: p.y - contentOffset.y)),
            pressure: pencil && touch.maximumPossibleForce > 0 ? Double(touch.force / touch.maximumPossibleForce) : nil,
            altitude: touch.altitudeAngle, azimuth: touch.azimuthAngle(in: self), roll: pencil ? touch.rollAngle : 0)
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gesture === tool || other === tool
    }
}

/// Follows the first touch; a second finger means zooming, so it cancels.
private final class ToolTouchRecognizer: UIGestureRecognizer {
    private let handler: (LoupeTouch.Phase, UITouch, UIEvent?) -> Void
    private var touch: UITouch?
    var isTracking: Bool { touch != nil }

    init(handler: @escaping (LoupeTouch.Phase, UITouch, UIEvent?) -> Void) {
        self.handler = handler
        super.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch {
            // (a resting palm must not stop the Pencil)
            guard touch.type != .pencil else { return touches.forEach { ignore($0, for: event) } }
            handler(.cancelled, touch, event)
            // The palm was down first: the Pencil takes over.
            if let pencil = touches.first(where: { $0.type == .pencil }) {
                self.touch = pencil
                handler(.began, pencil, event)
                return
            }
            self.touch = nil
            state = .cancelled
        } else if touches.count == 1, event.touches(for: self)?.count == 1, let first = touches.first {
            touch = first
            handler(.began, first, event)
            state = .began
        } else {
            state = .failed
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        handler(.moved, touch, event)
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(.ended, touches, event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(.cancelled, touches, event) }

    private func finish(_ phase: LoupeTouch.Phase, _ touches: Set<UITouch>, _ event: UIEvent) {
        guard let touch, touches.contains(touch) else { return }
        handler(phase, touch, event)
        self.touch = nil
        state = phase == .ended ? .ended : .cancelled
    }

    override func reset() { touch = nil }
}
