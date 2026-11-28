import AppKit
import PDFKit
import QuickLookUI
import SwiftUI

/// A PDF, drawn by PDFKit in a view of Wortel's own.
///
/// It was Quick Look until 2026-11-27, which shows a PDF well and is closed
/// to the app: nothing could be marked up there, ⌘F found nothing, ⌘+ did
/// nothing, and a PDF an agent built again opened back on page 1. Here the
/// pages scroll one under the other, as wide as the preview (never more
/// than twice their size), and ⌘+ and ⌘− move them with the text of every
/// other preview. The text can be selected and copied, a link followed
/// as `PDFLink` says: never as PDFKit would, which opens any link with
/// `NSWorkspace`, and a link to a `.command` runs it.
///
/// **Rewritten under its preview, it stays where it was read.** A build
/// writes the PDF again every few seconds (LaTeX, a report), and each
/// time the page and the point on it at the top of the view are put back,
/// and so is a zoom. The file is read whole, off the main thread, and never
/// mapped: a mapped file truncated by the next build faults the whole app
/// (`PreviewDocument` says the same of text). A read that lands mid-write
/// and is no PDF leaves the last good one on screen.
struct PDFPreview: View {
    @Bindable var document: PreviewDocument
    /// ⌘+ and ⌘−, as the ratio of the previews' type size to its default.
    let zoom: CGFloat
    @Bindable var find: PreviewFind
    /// Where mark-up finds this PDF (`MarkupViews`).
    var markup: MarkupViews?
    /// The layer is over it: the page takes no pointer of its own.
    var isMarkingUp = false

    /// Not a PDF PDFKit can open (locked, or damaged from the start): Quick
    /// Look, which asks for a password and knows more damage than we do.
    @State private var unreadable = false

    var body: some View {
        if unreadable {
            QuickLook(url: document.url)
        } else {
            // The version read here, so the file read again is this view's
            // to hear, whoever holds it.
            PDFPreviewView(url: document.url, version: document.contentVersion, zoom: zoom, document: document, find: find,
                           focusedMatch: find.focusedLine, query: find.query, reveal: document.lineReveal,
                           markup: markup, isMarkingUp: isMarkingUp, unreadable: $unreadable)
        }
    }
}

/// The `PDFView`, and what it is told.
private struct PDFPreviewView: NSViewRepresentable {
    let url: URL
    let version: Int
    let zoom: CGFloat
    let document: PreviewDocument
    let find: PreviewFind
    /// Read here so a step through the matches updates the view.
    let focusedMatch: Int?
    let query: String
    let reveal: PreviewDocument.LineReveal?
    var markup: MarkupViews?
    var isMarkingUp: Bool
    @Binding var unreadable: Bool

    func makeCoordinator() -> PDFPreviewCoordinator { PDFPreviewCoordinator() }

    func makeNSView(context: Context) -> PreviewPDFView {
        let view = PreviewPDFView()
        let coordinator = context.coordinator
        coordinator.view = view
        coordinator.document = document
        coordinator.find = find
        coordinator.markup = markup
        coordinator.onUnreadable = { unreadable = true }
        coordinator.zoom = zoom
        view.delegate = coordinator
        // A tab made again opens where it was read: the page and how far
        // down it, which `onTopLine` has been noting all along.
        coordinator.pending = PDFPlace(page: (document.anchorLine ?? 1) - 1, down: document.anchorOffset)
        view.isMarkingUp = isMarkingUp
        markup?.sign(pdf: view)
        coordinator.load(url, version: version)
        return view
    }

    func updateNSView(_ view: PreviewPDFView, context: Context) {
        let coordinator = context.coordinator
        coordinator.document = document
        coordinator.find = find
        coordinator.markup = markup
        view.isMarkingUp = isMarkingUp
        markup?.sign(pdf: view)
        find.searcher = { [weak coordinator] in coordinator?.search($0) }
        if coordinator.loaded != version { coordinator.load(url, version: version) }
        if coordinator.zoom != zoom {
            coordinator.zoom = zoom
            coordinator.fit(keepingPlace: true)
        }
        coordinator.show(match: focusedMatch, of: query)
        if let reveal {
            coordinator.go(toPage: reveal.line - 1)
            DispatchQueue.main.async { document.revealDone(reveal) }
        }
    }

    static func dismantleNSView(_ view: PreviewPDFView, coordinator: PDFPreviewCoordinator) {
        coordinator.stop()
    }
}

/// A place in a PDF: a page, from 0, and how far down it the view's top
/// is, in the page's points. What survives the file being read again, the
/// view being made again and a zoom.
struct PDFPlace: Equatable {
    var page: Int
    var down: CGFloat
}

/// PDFKit's view, with the pointer left alone while it is marked up: a
/// view on top takes the clicks, but PDFKit hears the pointer move through
/// a tracking area of its own (measured 2026-11-27) and would set the text
/// cursor over every line under the crosshair.
final class PreviewPDFView: PDFView {
    var isMarkingUp = false

    override func mouseMoved(with event: NSEvent) {
        guard !isMarkingUp else { return }
        super.mouseMoved(with: event)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyBackground()
    }

    /// The preview's own page colour around the pages, as every other
    /// preview has, resolved again when the Mac goes dark: a colour taken
    /// once keeps the light one.
    func applyBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            backgroundColor = Chrome.content.usingColorSpace(.sRGB) ?? Chrome.content
        }
    }
}

/// What a click on a link in a PDF does. A PDF is a file from anywhere (a
/// download, a server's, an agent's), and its links are its author's.
/// PDFKit's own answer opens any of them with `NSWorkspace`: a link to
/// `file:///…/run.command` runs it in Terminal at a click, and a scheme of
/// another app opens that app. A link within the PDF (to a page) is PDFKit's
/// and never comes here.
enum PDFLink: Equatable {
    /// A web address, to the browser, as a link in rendered Markdown goes.
    case web(URL)
    /// A file or a folder, shown in the Finder: never opened, which for a
    /// script or an app is running it.
    case reveal(URL)
    /// Anything else: nothing. Another app's scheme is not a PDF's to open.
    case none

    static func decide(_ url: URL) -> PDFLink {
        switch url.scheme?.lowercased() {
        case "http", "https": return .web(url)
        case "file": return .reveal(url)
        default: return .none
        }
    }
}

@MainActor
final class PDFPreviewCoordinator: NSObject, PDFViewDelegate {
    /// A link clicked in the PDF: as `PDFLink` says, never PDFKit's way.
    nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        switch PDFLink.decide(url) {
        case .web(let url): NSWorkspace.shared.open(url)
        case .reveal(let url):
            // Only what is there: a Finder with nothing selected says
            // nothing about a link to a file that is not.
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        case .none: break
        }
    }

    weak var view: PreviewPDFView?
    weak var document: PreviewDocument?
    weak var find: PreviewFind?
    var markup: MarkupViews?
    var onUnreadable: () -> Void = {}
    var zoom: CGFloat = 1
    /// The version of the file on screen, or being read.
    private(set) var loaded: Int?
    /// Where to open once a document is in: a tab made again.
    var pending: PDFPlace?
    /// The file's bytes, kept for searching them off the main thread.
    private var data: Data?
    /// The width the pages were last fitted to.
    private var fittedWidth: CGFloat = 0
    private var observers: [NSObjectProtocol] = []

    /// The widest a page is shown at the default type size: twice its own
    /// size. A wide window fitted a letter page 2.7 times over, a few
    /// lines to a screen.
    static let largest: CGFloat = 2

    // MARK: - Reading the file

    private var reading = 0

    func load(_ url: URL, version: Int) {
        loaded = version
        reading += 1
        let token = reading
        Task.detached(priority: .userInitiated) {
            // Not mapped: the next build truncates it.
            let data = try? Data(contentsOf: url)
            await MainActor.run { [weak self] in
                guard let self, token == self.reading else { return }
                self.show(data)
            }
        }
    }

    private func show(_ data: Data?) {
        guard let view else { return }
        guard let data, let pdf = PDFDocument(data: data), !pdf.isLocked, pdf.pageCount > 0 else {
            // A read mid-write: the last good one stays. A first read that
            // is no PDF at all is for Quick Look.
            if view.document == nil { onUnreadable() }
            return
        }
        let first = view.document == nil
        let place = first ? pending : self.place()
        pending = nil
        let zoomed = first ? nil : view.scaleFactor
        self.data = data
        if first { setUp(view) }
        view.document = pdf
        view.layoutDocumentView()
        if let zoomed, abs(zoomed - fitted) > 0.001 {
            // Zoomed by hand (a pinch): kept.
            view.scaleFactor = zoomed
        } else {
            fit(keepingPlace: false)
        }
        watchScroll()
        if let place { go(to: place) }
        markup?.changed()
        // The matches were in the old document.
        if let find, !find.query.isEmpty { search(find.query) }
    }

    private func setUp(_ view: PreviewPDFView) {
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.autoScales = false
        view.applyBackground()
        view.postsFrameChangedNotifications = true
        observers.append(NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: view, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resized() }
            })
    }

    /// Hear the view scroll, to note where it is read. PDFKit makes its
    /// scroll view with the first document: before that there is none.
    private func watchScroll() {
        guard let clip = view?.documentView?.enclosingScrollView?.contentView, clip !== watchedClip else { return }
        if let scrolled { NotificationCenter.default.removeObserver(scrolled) }
        watchedClip = clip
        clip.postsBoundsChangedNotifications = true
        scrolled = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.noteTop() }
            }
    }
    private weak var watchedClip: NSClipView?
    private var scrolled: NSObjectProtocol?

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if let scrolled { NotificationCenter.default.removeObserver(scrolled) }
        scrolled = nil
        reading += 1
    }

    // MARK: - Size

    /// The scale that fits the pages to the width, at the default type size.
    private var fitted: CGFloat {
        guard let view else { return 1 }
        // PDFKit's own answer for the size it is at now, which is the width
        // of the widest page with its margin, in continuous mode.
        let fit = view.scaleFactorForSizeToFit
        return min(fit > 0 ? fit : 1, Self.largest) * zoom
    }

    /// Fit the pages to the width, times the zoom.
    func fit(keepingPlace: Bool) {
        guard let view, view.document != nil else { return }
        let place = keepingPlace ? self.place() : nil
        fittedWidth = view.bounds.width
        view.scaleFactor = fitted
        if let place { go(to: place) }
    }

    /// A new width fits the pages again: a split dragged, a window resized.
    private func resized() {
        guard let view, view.document != nil, abs(view.bounds.width - fittedWidth) > 0.5 else { return }
        fit(keepingPlace: true)
    }

    // MARK: - Place

    /// The page at the top of the view, and how far down it the top is.
    func place() -> PDFPlace? {
        guard let view, let pdf = view.document else { return nil }
        // A point just inside the top edge, in the middle: the page there.
        let top = CGPoint(x: view.bounds.midX, y: view.bounds.maxY - 1)
        guard let page = view.page(for: top, nearest: true) else { return nil }
        let inPage = view.convert(top, to: page)
        let box = page.bounds(for: view.displayBox)
        return PDFPlace(page: pdf.index(for: page), down: max(box.maxY - inPage.y, 0))
    }

    func go(to place: PDFPlace) {
        guard let view, let pdf = view.document, pdf.pageCount > 0 else { return }
        let index = min(max(place.page, 0), pdf.pageCount - 1)
        guard let page = pdf.page(at: index) else { return }
        let box = page.bounds(for: view.displayBox)
        let y = box.maxY - min(max(place.down, 0), box.height)
        view.go(to: PDFDestination(page: page, at: CGPoint(x: box.minX, y: y)))
        noteTop()
    }

    func go(toPage index: Int) {
        go(to: PDFPlace(page: index, down: 0))
    }

    /// The document notes where it is read, as a page and a distance (in
    /// `visibleLine` and `visibleOffset`): a tab made again opens there.
    private func noteTop() {
        guard let place = place() else { return }
        document?.visibleLine = place.page + 1
        document?.visibleOffset = place.down
    }

    // MARK: - Find

    /// Each match as found: its page and where in the page's text.
    private var matches: [(page: Int, range: NSRange)] = []
    private var matchesQuery = ""
    private var shown: (query: String, match: Int?)?
    private var searching = 0

    /// The most matches counted: a word found 9,000 times in a long PDF is
    /// not stepped through one by one.
    nonisolated static let mostMatches = 2000

    /// Search the file's text off the main thread, in a document of its
    /// own: 300 pages took half a second on the main thread (measured
    /// 2026-11-27), a stall at every key typed.
    func search(_ query: String) {
        searching += 1
        let token = searching
        guard !query.isEmpty, let data else {
            matches = []
            matchesQuery = query
            highlight()
            find?.found(0, for: query)
            return
        }
        Task.detached(priority: .userInitiated) {
            let found = Self.matches(of: query, in: data)
            await MainActor.run { [weak self] in
                guard let self, token == self.searching else { return }
                self.matches = found
                self.matchesQuery = query
                self.shown = nil
                self.highlight()
                self.find?.found(found.count, for: query)
                if let find = self.find { self.show(match: find.focusedLine, of: find.query) }
            }
        }
    }

    nonisolated static func matches(of query: String, in data: Data) -> [(page: Int, range: NSRange)] {
        guard let pdf = PDFDocument(data: data) else { return [] }
        var found: [(page: Int, range: NSRange)] = []
        for selection in pdf.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive]) {
            guard let page = selection.pages.first, selection.numberOfTextRanges(on: page) > 0 else { continue }
            found.append((pdf.index(for: page), selection.range(at: 0, on: page)))
            if found.count >= mostMatches { break }
        }
        return found
    }

    private func selection(_ match: (page: Int, range: NSRange)) -> PDFSelection? {
        view?.document?.page(at: match.page)?.selection(for: match.range)
    }

    /// Every match marked on the pages, as Preview does.
    private func highlight() {
        guard let view else { return }
        let all = matches.prefix(500).compactMap { match -> PDFSelection? in
            let selection = selection(match)
            selection?.color = NSColor.findHighlightColor.withAlphaComponent(0.45)
            return selection
        }
        view.highlightedSelections = all.isEmpty ? nil : all
        if all.isEmpty { view.clearSelection() }
    }

    /// The match `index` selected and scrolled to, once per step.
    func show(match index: Int?, of query: String) {
        guard query == matchesQuery, shown?.query != query || shown?.match != index else { return }
        shown = (query, index)
        guard let view, let index, matches.indices.contains(index), let selection = selection(matches[index]) else { return }
        view.setCurrentSelection(selection, animate: false)
        view.go(to: selection)
    }
}

/// Anything that isn't text we can show, nor an image or a PDF. Quick Look
/// handles fonts and archives, and it costs a view to ask.
struct QuickLook: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        guard (view.previewItem as? NSURL) as URL? != url else { return }
        view.previewItem = url as NSURL
    }
}
