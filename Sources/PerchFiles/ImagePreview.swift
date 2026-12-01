import AppKit
import SwiftUI

struct ImagePreview: NSViewRepresentable {
    let image: CGImage

    func makeNSView(context: Context) -> ImagePreviewView { ImagePreviewView(image: image) }

    func updateNSView(_ view: ImagePreviewView, context: Context) { view.show(image) }
}

final class ImagePreviewView: NSView {
    private let canvas = ImagePreviewScrollView(frame: .zero)
    private let zoomLabel = NSTextField(labelWithString: "")
    private lazy var zoomOut = button("缩小图片", symbol: "minus", action: #selector(zoomOutImage))
    private lazy var zoomIn = button("放大图片", symbol: "plus", action: #selector(zoomInImage))
    private lazy var fit = button("适应窗口", symbol: "arrow.down.right.and.arrow.up.left", action: #selector(fitImage))

    init(image: CGImage) {
        super.init(frame: .zero)
        zoomLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        zoomLabel.textColor = .secondaryLabelColor
        zoomLabel.alignment = .center
        zoomLabel.setAccessibilityLabel("缩放比例")

        let controls = NSStackView(views: [zoomOut, zoomLabel, zoomIn, fit])
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 4
        controls.translatesAutoresizingMaskIntoConstraints = false
        canvas.translatesAutoresizingMaskIntoConstraints = false
        addSubview(canvas)
        addSubview(controls)
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: trailingAnchor),
            canvas.topAnchor.constraint(equalTo: topAnchor),
            canvas.bottomAnchor.constraint(equalTo: controls.topAnchor),
            controls.centerXAnchor.constraint(equalTo: centerXAnchor),
            controls.heightAnchor.constraint(equalToConstant: 26),
            controls.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            zoomLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 42),
            zoomOut.widthAnchor.constraint(equalToConstant: 24),
            zoomIn.widthAnchor.constraint(equalToConstant: 24),
            fit.widthAnchor.constraint(equalToConstant: 24)
        ])
        canvas.didUpdateZoom = { [weak self] in self?.updateControls() }
        show(image)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ image: CGImage) { canvas.show(image) }

    private func button(_ title: String, symbol: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.controlSize = .small
        button.toolTip = title
        button.setAccessibilityLabel(title)
        return button
    }

    private func updateControls() {
        let zoom = canvas.magnification
        let label = Double(zoom).formatted(.percent.precision(.fractionLength(0)))
        if zoomLabel.stringValue != label { zoomLabel.stringValue = label }
        zoomOut.isEnabled = zoom > canvas.minMagnification * 1.001
        zoomIn.isEnabled = zoom < canvas.maxMagnification * 0.999
        fit.isEnabled = zoomOut.isEnabled
    }

    @objc private func zoomInImage() { canvas.zoom(by: 1.25) }
    @objc private func zoomOutImage() { canvas.zoom(by: 1 / 1.25) }
    @objc private func fitImage() { canvas.fitImage() }
}

private final class ImagePreviewScrollView: OverlayScrollView {
    var didUpdateZoom: (() -> Void)?
    private let picture = NSImageView(frame: .zero)
    private var image: CGImage?
    private var viewportSize: NSSize?
    private var panOrigin: NSPoint?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        contentView = ImagePreviewClipView(frame: .zero)
        drawsBackground = false
        automaticallyAdjustsContentInsets = false
        allowsMagnification = true
        hasHorizontalScroller = true
        hasVerticalScroller = true
        usesPredominantAxisScrolling = false
        picture.imageScaling = .scaleNone
        picture.setAccessibilityLabel("图片预览")
        documentView = picture
        contentView.addGestureRecognizer(NSPanGestureRecognizer(target: self, action: #selector(pan(_:))))
    }

    required init?(coder: NSCoder) { nil }

    func show(_ image: CGImage) {
        guard self.image !== image else { return }
        self.image = image
        let size = NSSize(width: image.width, height: image.height)
        picture.image = NSImage(cgImage: image, size: size)
        picture.frame = NSRect(origin: .zero, size: size)
        viewportSize = nil
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let size = contentView.frame.size
        guard image != nil, size.width > 0, size.height > 0, viewportSize != size else { return }
        let wasFitted = viewportSize == nil || magnification <= minMagnification * 1.001
        let zoom = magnification
        viewportSize = size
        let fit = min(size.width / picture.frame.width, size.height / picture.frame.height)
        minMagnification = min(minMagnification, fit)
        maxMagnification = max(1, fit * 8)
        minMagnification = fit
        if wasFitted { fitImage() }
        else { setMagnification(zoom, centeredAt: visibleCenter) }
        didUpdateZoom?()
    }

    private var visibleCenter: NSPoint {
        NSPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
    }

    func zoom(by factor: CGFloat) {
        setMagnification(magnification * factor, centeredAt: visibleCenter)
    }

    func fitImage() {
        let center = NSPoint(x: picture.frame.midX, y: picture.frame.midY)
        setMagnification(minMagnification, centeredAt: center)
        let size = contentView.bounds.size
        scroll(to: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        didUpdateZoom?()
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.option), event.scrollingDeltaY != 0 else {
            super.scrollWheel(with: event)
            return
        }
        let point = contentView.convert(event.locationInWindow, from: nil)
        let sensitivity: CGFloat = event.hasPreciseScrollingDeltas ? 0.008 : 0.16
        setMagnification(magnification * exp(event.scrollingDeltaY * sensitivity), centeredAt: point)
    }

    @objc private func pan(_ gesture: NSPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard magnification > minMagnification * 1.001 else { return }
            panOrigin = contentView.bounds.origin
            NSCursor.closedHand.set()
        case .changed:
            guard let panOrigin else { return }
            let zero = contentView.convert(NSPoint.zero, from: self)
            let delta = contentView.convert(gesture.translation(in: self), from: self)
            scroll(to: NSPoint(x: panOrigin.x - (delta.x - zero.x), y: panOrigin.y - (delta.y - zero.y)))
        case .ended, .cancelled, .failed:
            if panOrigin != nil { NSCursor.arrow.set() }
            panOrigin = nil
        default: break
        }
    }

    private func scroll(to point: NSPoint) {
        let bounds = NSRect(origin: point, size: contentView.bounds.size)
        contentView.scroll(to: contentView.constrainBoundsRect(bounds).origin)
        reflectScrolledClipView(contentView)
    }
}

private final class ImagePreviewClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposedBounds)
        guard let picture = documentView?.frame else { return bounds }
        if picture.width < bounds.width { bounds.origin.x = picture.midX - bounds.width / 2 }
        if picture.height < bounds.height { bounds.origin.y = picture.midY - bounds.height / 2 }
        return bounds
    }
}
