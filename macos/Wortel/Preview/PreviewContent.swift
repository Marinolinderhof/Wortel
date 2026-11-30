import AppKit
import SwiftUI

/// What a preview window draws, per mode.
///
/// Source and Diff are both `DiffView` — the file is handed over as an
/// all-context diff — so the two share a font, a gutter and a scroll feel by
/// construction rather than by maintenance. Rendered is the same `MarkdownView`
/// the inspector used to host. A PDF is drawn by `PDFPreview`, an image by an
/// image view, and anything else that isn't text goes to Quick Look, which
/// knows more formats than we ever will.
struct PreviewContent: View {
    @Bindable var document: PreviewDocument
    @Bindable var find: PreviewFind
    @Bindable var settings: PreviewSettings
    /// Opens a file this document points at — a link in rendered Markdown — in a
    /// window of its own, through the app's one opener.
    var onOpenFile: ((URL) -> Void)?
    /// Mark-up over this preview (`Wortel/Markup/`), beside its find.
    var markup: MarkupSession?
    /// Where a link in a PDF goes: nil for a file's own rule (`PDFLink`).
    /// A browser tab's PDF follows its links in the tab.
    var onPDFLink: ((URL) -> Void)?
    @FocusState private var findFocused: Bool
    /// False for a tab kept built behind the one in front (`TabContent`).
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Group {
            if document.isPDF {
                // Drawn by Wortel, so it can be searched, zoomed and marked
                // up (`PDFPreview`). Before its first read too: a PDF never
                // flashes up as an empty text file.
                PDFPreview(document: document, find: find, markup: markup?.views,
                           isMarkingUp: markup.map { isEnabled && $0.isShown(over: document) } ?? false,
                           onLink: onPDFLink)
            } else if document.isBinary {
                // An image is shown as an image: at its own size, scaled down
                // only when it doesn't fit. Quick Look scales *up* to fill the
                // window, which turns a 16pt icon into a wall of blur.
                if PreviewMode.isImage(document.url) {
                    // The image keeps its size; the space around it is the
                    // view's, and a pinch zooms into it. Without the frame the
                    // whole tab shrinks to the picture and its header floats
                    // down to mid-column with it.
                    ImagePreview(url: document.url, version: document.contentVersion,
                                 markup: markup?.views, document: document)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    QuickLook(url: document.url)
                }
            } else {
                Group {
                    switch document.mode {
                    case .source: source
                    case .diff: diff
                    case .rendered: rendered
                    }
                }
                // A pinch is ⌘+ and ⌘− on the trackpad. A PDF pinches by
                // itself (PDFKit); text has a size, so the pinch moves it.
                // An SVG's picture zooms by itself (`ZoomingImageView`).
                .background(PreviewPinch(settings: settings, isActive: isEnabled && !showsPicture))
            }
        }
        // The marks and the note, over the content and under the find bar.
        // Not over a tab kept built behind the one in front.
        .overlay {
            if let markup, isEnabled, markup.isShown(over: document) {
                MarkupOverlayHost(session: markup)
            }
        }
        // Nothing left to mark: the marks' rows or blocks went with it.
        .onChange(of: document.markupPlace) { _, place in
            if place == nil { markup?.views.emptied() }
        }
        .safeAreaInset(edge: .top, spacing: 0) { findBar }
        .safeAreaInset(edge: .bottom, spacing: 0) { notices }
        // The bar searches whatever is on screen, so a mode switch re-runs it.
        .onChange(of: document.mode) { _, _ in
            find.update(lines: searchableLines)
            // Another view of the file: the marks were on the one before.
            // Not for a PDF, which is the same view in every mode.
            if !document.isPDF { markup?.end() }
        }
        .onChange(of: document.sourceLines.count) { _, _ in find.update(lines: searchableLines) }
        .onChange(of: document.diffLines.count) { _, _ in find.update(lines: searchableLines) }
        // Hidden behind another tab: the find field gives up the keyboard, or
        // typing would go on into a field nobody can see.
        .onChange(of: isEnabled) { _, enabled in
            if !enabled { findFocused = false }
        }
        .onChange(of: find.isPresented) { _, presented in
            if presented {
                find.update(lines: searchableLines)
                findFocused = true
            }
        }
    }

    /// Rendered mode of an SVG: a picture, not text.
    private var showsPicture: Bool {
        document.mode == .rendered && PreviewMode.isSVG(document.url)
    }

    /// What ⌘F searches: the lines the window is actually showing. Rendered
    /// Markdown has no lines to point at, so the bar doesn't open over it.
    private var searchableLines: [DiffLine] {
        switch document.mode {
        case .source: return document.sourceLines
        case .diff: return document.diffLines
        case .rendered: return []
        }
    }

    @ViewBuilder
    private var findBar: some View {
        if find.isPresented {
            FindBar(query: $find.query, summary: find.summary, canStep: !find.matches.isEmpty,
                    focused: $findFocused, next: find.next, previous: find.previous,
                    dismiss: find.dismiss)
        }
    }

    @ViewBuilder
    private var source: some View {
        if document.sourceLines.isEmpty {
            empty("Empty file")
        } else {
            DiffView(lines: document.sourceLines,
                     highlights: document.sourceHighlights,
                     focusedLine: find.focusedLine,
                     fontSize: settings.fontSize,
                     gutter: .file,
                     anchorLine: document.anchorLine,
                     anchorOffset: document.anchorOffset,
                     onTopLine: { document.visibleLine = $0; document.visibleOffset = $1 },
                     reveal: document.lineReveal,
                     onRevealed: { document.revealDone($0) },
                     onSelectLine: { document.selectedLine = $0 },
                     markup: markup?.views)
        }
    }

    @ViewBuilder
    private var diff: some View {
        if !document.diffLoaded {
            // Deliberately blank rather than a spinner: the diff arrives in a
            // few milliseconds, and a spinner that flashes for one frame reads
            // as jank rather than as progress.
            Color.clear
        } else if document.diffIsBinary {
            empty("Binary file")
        } else if document.diffLines.isEmpty {
            empty("No changes to this file")
        } else {
            DiffView(lines: document.diffLines,
                     highlights: document.diffHighlights,
                     focusedLine: find.focusedLine,
                     fontSize: settings.fontSize,
                     anchorLine: document.anchorLine,
                     anchorOffset: document.anchorOffset,
                     onTopLine: { document.visibleLine = $0; document.visibleOffset = $1 },
                     reveal: document.lineReveal,
                     onRevealed: { document.revealDone($0) },
                     onSelectLine: { document.selectedLine = $0 },
                     markup: markup?.views)
        }
    }

    @ViewBuilder
    private var rendered: some View {
        if PreviewMode.isSVG(document.url) {
            // The picture the code makes. NSImage renders SVG as vector, so it's
            // sharp at any size rather than a bitmap of one.
            ImagePreview(url: document.url, version: document.contentVersion,
                         markup: markup?.views, document: document)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if document.blocks.isEmpty {
            empty("Empty document")
        } else {
            // Rendered text has a type *scale*, not a font size — headings and
            // code sit in fixed proportion to the body. So ⌘+ moves the whole
            // sheet by the ratio the source view is running at.
            MarkdownView(blocks: document.blocks,
                         scale: settings.fontSize / PreviewSettings.defaultFontSize,
                         isSelected: document.selectsAll,
                         anchorLine: document.anchorLine,
                         anchorOffset: document.anchorOffset,
                         onTopLine: { document.visibleLine = $0; document.visibleOffset = $1 },
                         reveal: document.lineReveal,
                         onRevealed: { document.revealDone($0) },
                         // A document's links and images are relative to where
                         // the file *is*, and this is the only view that knows.
                         baseURL: document.url,
                         onOpenFile: onOpenFile,
                         markup: markup?.views,
                         reportsFrames: markup?.isOn == true && isEnabled)
                .onExitCommand { document.selectsAll = false }
        }
    }

    /// The things the window owes the truth about. A strip under the content
    /// rather than a dialog, because neither stops you reading.
    @ViewBuilder
    private var notices: some View {
        let truncated = document.mode == .diff ? document.diffTruncated : document.sourceTruncated
        if document.isMissing || truncated || document.isAlias {
            HStack(spacing: 6) {
                Image(systemName: noticeSymbol(truncated: truncated))
                Text(noticeText(truncated: truncated))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.thinMaterial)
            .overlay(alignment: .top) { Divider() }
        }
    }

    private func noticeSymbol(truncated: Bool) -> String {
        if document.isMissing { return "questionmark.circle" }
        if truncated { return "scissors" }
        return "arrow.up.forward"
    }

    /// One strip, in order of urgency: gone, cut short, or somewhere else. An
    /// alias is the mildest — it's not a problem, it's a fact you'd otherwise
    /// have to discover by editing the wrong copy.
    private func noticeText(truncated: Bool) -> String {
        if document.isMissing { return "This file is no longer on disk" }
        if truncated { return "Showing the first \(PreviewDocument.maxLines) lines" }
        return "Alias. The file is at "
            + document.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ImagePreview: NSViewRepresentable {
    let url: URL
    /// Changes only when the file does — see `PreviewDocument.contentVersion`.
    let version: Int
    /// Where mark-up finds this picture (`MarkupViews`).
    var markup: MarkupViews?
    /// Told this view is one ⌘+ ⌘− ⌘0 zoom (`PreviewDocument.sign(picture:)`).
    var document: PreviewDocument?

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator { var loaded: Int? }

    func makeNSView(context: Context) -> ZoomingImageView {
        let view = ZoomingImageView()
        view.picture.image = NSImage(contentsOf: url)
        view.arrange()
        context.coordinator.loaded = version
        register(view)
        return view
    }

    func updateNSView(_ view: ZoomingImageView, context: Context) {
        register(view)
        // Re-read rather than trusting NSImage's URL cache — an agent rewriting
        // an icon has to redraw here — but only when the file actually moved.
        // The zoom stays: it is the reader's, not the file's.
        guard context.coordinator.loaded != version else { return }
        context.coordinator.loaded = version
        view.picture.image = NSImage(contentsOf: url)
        view.arrange()
        markup?.changed()
    }

    private func register(_ view: ZoomingImageView) {
        markup?.sign(view.picture)
        document?.sign(picture: view)
    }
}

/// A trackpad pinch over a text preview, as the type size.
///
/// The text views are a table (`DiffView`) and a SwiftUI scroll view
/// (`MarkdownView`), and neither hears a magnify event: it climbs the
/// responder chain and is dropped. So the pinch is taken before it is sent,
/// for this view's window and only inside its frame, which is the frame of
/// the text it sits behind. The size is the one ⌘+ sets, whole points, so
/// a pinch and the keys never disagree and every window follows.
private struct PreviewPinch: NSViewRepresentable {
    let settings: PreviewSettings
    /// False for a tab kept built behind the one in front: it has a frame
    /// on screen too, under the one being read.
    let isActive: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.view = view
        context.coordinator.settings = settings
        context.coordinator.isActive = isActive
        context.coordinator.start()
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.settings = settings
        context.coordinator.isActive = isActive
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        weak var view: NSView?
        var settings: PreviewSettings?
        var isActive = false
        private var monitor: Any?
        /// The size when this pinch began, and how far it has opened since.
        private var from: CGFloat = 0
        private var opened: CGFloat = 0
        private var pinching = false

        func start() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .magnify) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard let settings else { return event }
            // Every pinch is weighed afresh where it begins: one whose end
            // never came must not take the next one, anywhere. And one in
            // another window was never this one's.
            if event.phase == .began { pinching = false }
            if pinching, event.window !== view?.window { pinching = false }
            // The rest of a pinch that began here stays here, wherever
            // the pointer has gone since.
            if !pinching {
                guard event.phase == .began, isActive, let view, let window = view.window,
                      event.window === window, !view.isHiddenOrHasHiddenAncestor,
                      view.bounds.contains(view.convert(event.locationInWindow, from: nil))
                else { return event }
                pinching = true
                from = settings.fontSize
                opened = 0
            }
            opened += event.magnification
            let range = PreviewSettings.range
            let wanted = (from * (1 + opened)).rounded()
            let size = min(max(wanted, range.lowerBound), range.upperBound)
            // Past an end, the pinch starts again from it: turning back
            // moves the size at once, not after the overshoot is undone.
            if size != wanted {
                from = size
                opened = 0
            }
            if size != settings.fontSize { settings.fontSize = size }
            if event.phase == .ended || event.phase == .cancelled { pinching = false }
            return nil
        }
    }
}
