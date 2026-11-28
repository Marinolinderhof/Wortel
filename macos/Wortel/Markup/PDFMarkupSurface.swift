import AppKit
import PDFKit

/// Mark-up over a PDF: `PDFPreview`'s `PDFView`.
///
/// A mark is tied to a page. A drawn area is kept in the page's points
/// from its top-left corner as it is shown, so it scrolls and zooms with
/// the page: PDFKit zooms by magnifying its scroll view, and the clip
/// view's bounds say both a scroll and a zoom, in the frame the pages
/// move. A click picks the line of text under it, as a click on a page
/// picks an element; a click where no text is picks nothing.
///
/// A picture is drawn from the page itself, never taken from the screen:
/// PDFKit draws its pages in layers `cacheDisplay` does not see (measured
/// 2026-11-27: a picture of a page of text came out blank), and a page
/// drawn anew is as sharp as it is asked to be, at any zoom.
///
/// A PDF is rewritten under its preview as a build makes it again (LaTeX,
/// a report, a generated invoice). A picked line looks for its words again
/// on its page and the pages near it, and has no place when they are gone
/// or found more than once with nothing to choose between them. A drawn
/// area stays on its page where it was: a page has no rows to follow, and
/// what is drawn around is often a figure with no words of its own.
@MainActor
final class PDFMarkupSurface: MarkupSurface {
    private let views: MarkupViews
    private weak var layer: NSView?
    private var moved: (() -> Void)?
    private let watch = ViewWatch()

    private struct Tie {
        /// The page, from 0.
        var page: Int
        /// A picked line: where it is on the page, in the page's own space
        /// (PDF points from the media box's corner, unrotated). Nil for a
        /// drawn area, which is tied to the whole page.
        var line: CGRect?
        /// The picked line's words, to find it by after a rewrite.
        var text: String?
        /// The document the page and the line were found in: another one
        /// is the file read again, or the same file in another window.
        weak var document: PDFDocument?
        var lost = false
    }
    private var ties: [Int: Tie] = [:]

    /// How many pages either way a picked line is looked for after the
    /// file was rewritten: a paragraph added above it pushes it onto the
    /// next page, not ten pages on.
    private static let reach = 3

    init(views: MarkupViews) {
        self.views = views
    }

    private var pdf: PDFView? { views.pdf }
    /// PDFKit's own scroll view, inside the `PDFView`: what scrolls, and
    /// what zooms, by its magnification.
    private var scroll: NSScrollView? { pdf?.documentView?.enclosingScrollView }

    var view: NSView? { scroll }
    var picksThings: Bool { true }
    var scrollsInside: Bool { false }
    var readingColumn: CGRect? { nil }

    // MARK: - On and off

    /// The layer, and with it which of the file's previews the marks are
    /// on, where the file is shown more than once (`MarkupViews`).
    func attach(to layer: NSView) {
        self.layer = layer
        views.layer = layer
    }

    func activate(moved: @escaping () -> Void) {
        self.moved = moved
        views.onChange = { [weak self] in self?.changed() }
        observe()
        // The file may have been made again while nothing was listening:
        // after a copy mark-up is off, and the agent handed the note builds
        // the PDF anew.
        find()
    }

    func deactivate(forgetting: Bool) {
        moved = nil
        views.onChange = {}
        watch.stop()
        if forgetting { ties = [:] }
    }

    /// Watch the clip view that is there now: a scroll and a zoom both
    /// move its bounds, a resize its frame. The view is made anew with its
    /// tab.
    private func observe() {
        watch.watch(scroll?.contentView, scrolling: true) { [weak self] in self?.moved?() }
    }

    /// Another view, or another document in it: each picked line finds its
    /// words again, and every mark its page.
    private func changed() {
        observe()
        find()
        moved?()
    }

    private func find() {
        guard let document = pdf?.document else { return }
        for number in Array(ties.keys) {
            guard var tie = ties[number], tie.document !== document else { continue }
            tie.document = document
            if let text = tie.text, let line = tie.line {
                if let found = Self.find(text, near: tie.page, at: line, in: document) {
                    (tie.page, tie.line) = (found.page, found.line)
                    tie.lost = false
                } else {
                    tie.lost = true
                }
            } else {
                tie.lost = tie.page >= document.pageCount
            }
            ties[number] = tie
        }
    }

    /// Where `text` is now, as a whole line, looking on `page` first and
    /// then the pages either side, nearest first and the next before the
    /// one before: text added above pushes a line down. Where a page has it
    /// more than once, the one nearest to where it was; where the nearest
    /// page that has it has two as near as each other, nowhere: a guess
    /// would put the mark on the wrong line. A whole line only: a heading
    /// "Results" renamed must not land on "Results and discussion", nor
    /// "Total" inside "Grand Total" (found in review, 2026-11-27).
    static func find(_ text: String, near page: Int, at line: CGRect,
                     in document: PDFDocument) -> (page: Int, line: CGRect)? {
        var order = [page]
        for step in 1...reach { order += [page + step, page - step] }
        for index in order where index >= 0 && index < document.pageCount {
            guard let candidate = document.page(at: index), let words = candidate.string, !words.isEmpty else { continue }
            var found: [CGRect] = []
            var from = words.startIndex
            while let range = words.range(of: text, range: from..<words.endIndex) {
                from = range.upperBound
                guard isLine(range, of: words) else { continue }
                let span = NSRange(range, in: words)
                if let selection = candidate.selection(for: span) {
                    let box = selection.bounds(for: candidate)
                    if !box.isEmpty { found.append(box) }
                }
                if found.count > 50 { break }
            }
            guard !found.isEmpty else { continue }
            if found.count == 1 { return (index, found[0]) }
            // Several on this page: the one nearest where it was, if one is
            // clearly nearer.
            func distance(_ box: CGRect) -> CGFloat { hypot(box.midX - line.midX, box.midY - line.midY) }
            let sorted = found.sorted { distance($0) < distance($1) }
            if index == page, distance(sorted[1]) - distance(sorted[0]) > 1 { return (index, sorted[0]) }
            return nil
        }
        return nil
    }

    /// Whether `range` of a page's words is a line of its own: a line
    /// break or the page's start before it, and one or its end after, with
    /// nothing but spaces between.
    static func isLine(_ range: Range<String.Index>, of words: String) -> Bool {
        let before = words[..<range.lowerBound].reversed().first { $0 != " " && $0 != "\t" }
        let after = words[range.upperBound...].first { $0 != " " && $0 != "\t" }
        return (before.map(\.isNewline) ?? true) && (after.map(\.isNewline) ?? true)
    }

    // MARK: - Where things are

    /// The page shown at `point` of the layer, and the point in its space.
    private func page(at point: CGPoint, nearest: Bool) -> (page: PDFPage, at: CGPoint)? {
        guard let pdf, let layer else { return nil }
        let inView = pdf.convert(point, from: layer)
        guard let page = pdf.page(for: inView, nearest: nearest) else { return nil }
        return (page, pdf.convert(inView, to: page))
    }

    /// A rect of a page's space, as the layer shows it.
    private func shown(_ rect: CGRect, of page: PDFPage) -> CGRect? {
        guard let pdf, let layer else { return nil }
        return layer.convert(pdf.convert(rect, from: page), from: pdf)
    }

    /// A page as it is shown: its box, turned as it is turned.
    private func shown(_ page: PDFPage) -> CGRect? {
        guard let pdf else { return nil }
        return shown(page.bounds(for: pdf.displayBox), of: page)
    }

    /// The part of the layer pages show in: the clip view, with no scroller.
    private var clip: CGRect? {
        guard let layer, let scroll else { return nil }
        return scroll.clip(in: layer).intersection(layer.bounds)
    }

    /// The line of text at `point`, where there is one: the point is on
    /// it, not beside it, and it has words.
    /// `words` are the page's own, to find the line by again; `text` is
    /// them made safe to copy.
    private func line(at point: CGPoint) -> (page: PDFPage, box: CGRect, words: String, text: String)? {
        guard let (page, at) = page(at: point, nearest: false),
              let selection = page.selectionForLine(at: at),
              let words = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty,
              let text = MarkText.fromPage(words, most: 400) else { return nil }
        // Measured as a run of the page's text, as it is found again after
        // a rewrite (`find`): a line's own box has its leading in it, and
        // the two differ by a few points.
        // Its words alone: the line's own run ends in its line break, and
        // that is drawn taller.
        var box = selection.bounds(for: page)
        if selection.numberOfTextRanges(on: page) > 0, let all = page.string {
            let line = selection.range(at: 0, on: page)
            let within = NSRange(location: max(line.location - 1, 0), length: line.length + 2)
                .intersection(NSRange(location: 0, length: (all as NSString).length)) ?? line
            let exact = (all as NSString).range(of: words, options: [], range: within)
            if exact.location != NSNotFound, let run = page.selection(for: exact) { box = run.bounds(for: page) }
        }
        guard !box.isEmpty, box.insetBy(dx: -2, dy: -4).contains(at) else { return nil }
        return (page, box, words, text)
    }

    // MARK: - Marks

    func probe(at point: CGPoint, reply: @escaping (CGRect?) -> Void) {
        guard let found = line(at: point) else { return reply(nil) }
        reply(shown(found.box, of: found.page))
    }

    func pick(_ number: Int, at point: CGPoint, unless picked: [Int], reply: @escaping (MarkPick?) -> Void) {
        guard let pdf, let document = pdf.document, let found = line(at: point) else { return reply(nil) }
        let (page, box, text) = (found.page, found.box, found.text)
        let index = document.index(for: page)
        // A line picked already is that mark.
        if let already = picked.first(where: { number in
            guard let tie = ties[number], !tie.lost, tie.page == index, let line = tie.line else { return false }
            return abs(line.midY - box.midY) < 1 && abs(line.midX - box.midX) < 1
        }) {
            return reply(.already(already))
        }
        ties[number] = Tie(page: index, line: box, text: found.words, document: document)
        guard let placement = placement(of: number) else { return reply(nil) }
        var details = MarkDetails()
        details.kind = "line"
        details.page = index + 1
        details.text = text
        let words = text.unicodeScalars.count > 48
            ? String(String.UnicodeScalarView(text.unicodeScalars.prefix(47))) + "\u{2026}" : text
        reply(.tied(MarkTie(placement: placement, name: "line \"\(words)\"", details: details)))
    }

    func tie(_ number: Int, to box: CGRect, reply: @escaping (MarkTie?) -> Void) {
        // The page the ink starts on, or the nearest: `box` has room
        // around the ink, and a stroke begun in the gap between two pages
        // belongs to the page it was drawn toward.
        guard let pdf, let document = pdf.document,
              let page = page(at: MarkStroke.inkCorner(of: box), nearest: true)?.page else { return reply(nil) }
        let index = document.index(for: page)
        ties[number] = Tie(page: index, document: document)
        guard let placement = placement(of: number) else { return reply(nil) }
        var details = MarkDetails()
        details.page = index + 1
        details.text = text(in: box, on: page)
        reply(MarkTie(placement: placement, name: nil, details: details))
    }

    /// The words inside an area of the layer, a line at a time: what an
    /// agent can find in the file the PDF was made from.
    private func text(in box: CGRect, on page: PDFPage) -> String? {
        guard let pdf, let layer else { return nil }
        let inPage = pdf.convert(pdf.convert(box, from: layer), to: page)
        guard let selection = page.selection(for: inPage) else { return nil }
        let lines = selection.selectionsByLine().compactMap { line in
            line.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        return MarkText.fromPage(lines.joined(separator: "\n"), most: 2000, lines: true)
    }

    func placement(of number: Int) -> MarkPlacement? {
        guard let tie = ties[number], !tie.lost, let pdf, let document = pdf.document,
              tie.document === document, let page = document.page(at: tie.page),
              let clip else { return nil }
        let scale = pdf.scaleFactor
        guard scale > 0 else { return nil }
        if let line = tie.line {
            guard let box = shown(line, of: page) else { return nil }
            return MarkPlacement(origin: box.origin, size: box.size, scale: scale, clip: clip)
        }
        guard let box = shown(page) else { return nil }
        return MarkPlacement(origin: box.origin, size: box.size, scale: scale, clip: clip)
    }

    func forget(_ number: Int) { ties[number] = nil }

    // MARK: - Scrolling

    func reveal(_ mark: Mark, coveredBelow covered: CGFloat) {
        guard let layer, let scroll, let placement = placement(of: mark.number) else { return }
        scroll.reveal(placement.box(of: mark.shape), within: placement.clip, of: layer, coveredBelow: covered)
    }

    /// The pages move in the frame the clip view does. Nothing is owed.
    func expectsMove(deltaX: CGFloat, deltaY: CGFloat) -> Bool { false }

    // MARK: - Pictures

    /// The pages under `rect`, drawn anew: two pixels a point of the page
    /// at least, so a mark on a page shown small is still read.
    func capture(_ rect: CGRect, reply: @escaping (MarkCapture?) -> Void) {
        guard let pdf, let layer, let document = pdf.document else { return reply(nil) }
        let showing = rect.intersection(layer.bounds).integral
        guard !showing.isNull, showing.width >= 1, showing.height >= 1 else { return reply(nil) }
        let scale = max(pdf.scaleFactor, 0.01)
        let most = CGFloat(ViewPicture.mostPixels)
        let density = min(max(2, 2 / scale), most / showing.width, most / showing.height)
        let width = max(Int((showing.width * density).rounded()), 1)
        let height = max(Int((showing.height * density).rounded()), 1)
        guard let context = CGContext.picture(width: width, height: height) else { return reply(nil) }
        context.setFillColor(PDFPicture.gap(of: pdf))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // The layer, from its top-left, to the picture, from its bottom-left.
        let toPicture = CGAffineTransform(translationX: 0, y: CGFloat(height))
            .scaledBy(x: density, y: -density)
            .translatedBy(x: -showing.minX, y: -showing.minY)
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index), let box = shown(page), box.intersects(showing),
                  let drawn = PDFPicture.Page(page, in: pdf, through: { layer.convert($0, from: pdf) },
                                              then: toPicture) else { continue }
            drawn.draw(in: context)
        }
        guard let image = context.makeImage() else { return reply(nil) }
        reply(MarkCapture(image: image, showing: showing))
    }

    /// The pages with marks on them, one under the other in page order, in
    /// their own points: what the note is about, and not the hundred pages
    /// around it.
    func whole(_ marks: [Mark], reply: @escaping (MarkupWhole?) -> Void) {
        guard let pdf, let layer, let document = pdf.document else { return reply(nil) }
        let scale = pdf.scaleFactor
        guard scale > 0 else { return reply(nil) }
        let marked = marks.compactMap { mark -> (mark: Mark, page: Int)? in
            guard let tie = ties[mark.number], !tie.lost, tie.document === document else { return nil }
            return (mark, tie.page)
        }
        let pages = Array(Set(marked.map(\.page))).sorted()
        guard !pages.isEmpty else { return reply(nil) }

        // Each page's size as shown, in its points, and where it goes.
        var laid: [(index: Int, shownBox: CGRect, place: CGRect)] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        for index in pages {
            guard let page = document.page(at: index), let box = shown(page) else { continue }
            let size = CGSize(width: box.width / scale, height: box.height / scale)
            if !laid.isEmpty { y += PDFPicture.between }
            laid.append((index, box, CGRect(origin: CGPoint(x: 0, y: y), size: size)))
            y += size.height
            width = max(width, size.width)
        }
        guard !laid.isEmpty, width > 0, y > 0 else { return reply(nil) }
        // Narrower pages in the middle.
        for i in laid.indices { laid[i].place.origin.x = ((width - laid[i].place.width) / 2).rounded() }
        let size = CGSize(width: width, height: y)

        var placements: [Int: MarkPlacement] = [:]
        var own: [Int: MarkupWhole.Own] = [:]
        var drawn: [PDFPicture.Page] = []
        let all = CGRect(origin: .zero, size: size)
        // The whole counts from its top-left; it is drawn from its
        // bottom-left (`MarkupCanvas`).
        let flip = CGAffineTransform(translationX: 0, y: size.height).scaledBy(x: 1, y: -1)
        for item in laid {
            guard let page = document.page(at: item.index) else { continue }
            // The layer's points to the whole's, for this page: from its
            // corner as shown to its place, a point of the page to one.
            func toWhole(_ point: CGPoint) -> CGPoint {
                CGPoint(x: item.place.minX + (point.x - item.shownBox.minX) / scale,
                        y: item.place.minY + (point.y - item.shownBox.minY) / scale)
            }
            for (mark, index) in marked where index == item.index {
                guard let tie = ties[mark.number] else { continue }
                let placement: MarkPlacement
                if let line = tie.line, let box = shown(line, of: page) {
                    placement = MarkPlacement(origin: toWhole(box.origin),
                                              size: CGSize(width: box.width / scale, height: box.height / scale),
                                              scale: 1, clip: all)
                } else {
                    placement = MarkPlacement(origin: item.place.origin, size: item.place.size, scale: 1, clip: all)
                }
                placements[mark.number] = placement
                // What the details say: the page it is on now, and its box
                // on that page, not in the pages stacked for the picture
                // (found in review, 2026-11-27: a mark on page 3 said y 1408).
                own[mark.number] = .init(page: index + 1,
                                         bounds: placement.box(of: mark.shape)
                                            .offsetBy(dx: -item.place.minX, dy: -item.place.minY))
            }
            if let page = PDFPicture.Page(page, in: pdf, through: { toWhole(layer.convert($0, from: pdf)) },
                                          then: flip) {
                drawn.append(page)
            }
        }
        let screen = (scroll?.contentView.bounds.height ?? pdf.bounds.height) / scale
        let visible = CGRect(x: 0, y: 0, width: width, height: max(screen, 1))
        // Drawn here, on the main thread: a page's annotations (a form's
        // fields, highlights, notes) are PDFKit's to draw, and are not in
        // its content (`PDFPicture.Page.draw`).
        let (part, isPart) = MarkupPicture.part(
            of: size, screen: visible.height,
            marks: marked.compactMap { placements[$0.mark.number]?.box(of: $0.mark.shape) })
        let background = PDFPicture.gap(of: pdf)
        guard let canvas = MarkupCanvas(part: part, isPart: isPart, wholeHeight: size.height,
                                        background: background) else { return reply(nil) }
        for page in drawn { page.draw(in: canvas.context) }
        var whole = MarkupWhole(canvas: canvas, size: size, visible: visible, placements: placements)
        whole.background = background
        whole.own = own
        reply(whole)
    }
}

/// Drawing a PDF's pages for mark-up's pictures.
enum PDFPicture {
    /// The room between two pages in a picture of several, in points.
    static let between: CGFloat = 16

    /// What is behind the pages, as the preview shows it.
    @MainActor
    static func gap(of view: PDFView) -> CGColor {
        var colour = CGColor(gray: 0.5, alpha: 1)
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            colour = view.backgroundColor.usingColorSpace(.sRGB)?.cgColor ?? view.backgroundColor.cgColor
        }
        return colour
    }

    /// One page and where its space goes in a picture. Drawn on the main
    /// thread: its annotations are PDFKit's.
    @MainActor
    struct Page {
        let page: PDFPage
        let ref: CGPDFPage
        let box: PDFDisplayBox
        /// The page's crop box, in its own space: nothing outside it shows.
        let crop: CGRect
        /// The page's space to the picture's.
        let transform: CGAffineTransform

        /// `page` as `view` shows it, through `toTarget` (from the view's
        /// points to the target's), then `then`. Measured by carrying three
        /// points of the page through the view, so a page turned or cropped
        /// is drawn as it is shown, with no rule of its own here.
        init?(_ page: PDFPage, in view: PDFView, through toTarget: (CGPoint) -> CGPoint,
              then: CGAffineTransform) {
            guard let ref = page.pageRef else { return nil }
            let origin = toTarget(view.convert(CGPoint.zero, from: page))
            let x = toTarget(view.convert(CGPoint(x: 1, y: 0), from: page))
            let y = toTarget(view.convert(CGPoint(x: 0, y: 1), from: page))
            let map = CGAffineTransform(a: x.x - origin.x, b: x.y - origin.y,
                                        c: y.x - origin.x, d: y.y - origin.y,
                                        tx: origin.x, ty: origin.y)
            guard map.a.isFinite, map.d.isFinite, abs(map.a * map.d - map.b * map.c) > 1e-9 else { return nil }
            self.page = page
            self.ref = ref
            box = view.displayBox
            crop = page.bounds(for: view.displayBox)
            transform = map.concatenating(then)
        }

        /// On white, as a page is shown, whatever the PDF puts behind it,
        /// and its annotations on top, as `PDFView` draws them: a filled
        /// field drawn without them is a blank one (found in review,
        /// 2026-11-27). A link draws nothing in the view, and nothing here.
        func draw(in context: CGContext) {
            context.saveGState()
            context.concatenate(transform)
            context.clip(to: crop)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(crop)
            context.drawPDFPage(ref)
            for annotation in page.annotations where annotation.shouldDisplay && annotation.type != "Link" {
                context.saveGState()
                annotation.draw(with: box, in: context)
                context.restoreGState()
            }
            context.restoreGState()
        }
    }
}
