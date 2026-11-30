import AppKit

/// An image at its own size, or fitted, that a pinch and ⌘+ ⌘− ⌘0 zoom.
///
/// The picture is the scroll view's document, fitted in the view's points:
/// never above its own size, so a 16pt icon stays a 16pt icon, and scaled
/// down to whichever axis runs out first. A zoom magnifies it from that fit
/// (1) to eight times it, as Preview does: what scrolls is the picture and
/// nothing round it, and an axis it does not fill keeps it centred
/// (`CenteringClipView`). Only the picture has the backing.
final class ZoomingImageView: NSScrollView, PictureZoom {
    let picture: NSImageView = BackedImageView()
    var zoomView: NSView? { self }

    init() {
        super.init(frame: .zero)
        contentView = CenteringClipView()
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        // A zoomed picture is panned, diagonally too. AppKit's default
        // locks a scroll to the axis it mostly moves on, which is right for
        // reading lines and felt stuck on a picture (owner, 2026-11-30).
        usesPredominantAxisScrolling = false
        allowsMagnification = true
        minMagnification = 1
        maxMagnification = 8
        picture.imageScaling = .scaleProportionallyDown
        picture.imageAlignment = .alignCenter
        documentView = picture
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Called on every resize, so the fit follows the window.
    override func tile() {
        super.tile()
        arrange()
    }

    /// The picture fitted to the view at no zoom. To the view's own size,
    /// not its clip view's: a scroller that comes with a zoom must not
    /// shrink the fit under it.
    func arrange() {
        let room = bounds.size
        var size = room
        if let natural = picture.image?.size, natural.width > 0, natural.height > 0 {
            let factor = min(1, room.width / natural.width, room.height / natural.height)
            // Down, and never past the view: a split leaves it 412.5 wide,
            // and 413 would scroll by half a point before any zoom.
            size = CGSize(width: max(min((natural.width * factor).rounded(.down), room.width), 1),
                          height: max(min((natural.height * factor).rounded(.down), room.height), 1))
        }
        guard picture.frame.size != size else { return }
        picture.frame = CGRect(origin: .zero, size: size)
    }

    func zoom(by step: Int) {
        let middle = NSPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        let target = step == 0 ? minMagnification : magnification * pow(PictureZoomStep.factor, CGFloat(step))
        setMagnification(min(max(target, minMagnification), maxMagnification), centeredAt: middle)
    }
}

/// A clip view that keeps what it shows centred on any axis it is larger
/// than, instead of pinning it to a corner.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let document = documentView?.frame else { return rect }
        if rect.width > document.width { rect.origin.x = document.minX - (rect.width - document.width) / 2 }
        if rect.height > document.height { rect.origin.y = document.minY - (rect.height - document.height) / 2 }
        return rect
    }
}

/// An image at its own size.
///
/// `.scaleProportionallyDown` is the whole point: it fits an image too big for
/// the window and leaves everything else exactly as authored. A 16×16 icon
/// should look like a 16×16 icon — blown up to 700pt it tells you nothing about
/// itself except that it's blurry.
///
/// A transparent PNG on a transparent background is an invisible PNG, so the
/// picture gets a backing. Resolved again whenever the appearance changes: a
/// `cgColor` is a fixed colour, and one taken when the view was made kept the
/// light backing after the Mac went dark.
private final class BackedImageView: NSImageView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyBacking()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyBacking()
    }

    private func applyBacking() {
        wantsLayer = true
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.5).cgColor
        }
    }
}
