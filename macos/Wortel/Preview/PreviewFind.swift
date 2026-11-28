import Foundation
import Observation

/// ⌘F over whatever the window is currently showing.
///
/// Hand-rolled because the thing being searched is an `NSTableView` of
/// hand-drawn rows, not text: `NSTextFinder` has nothing to attach to. That
/// bounds the feature honestly — it finds *lines*, moves the selection to them
/// and counts them, which is what you want in a file you're reading rather than
/// editing. Matching a substring inside the line would mean teaching the cell to
/// draw a second kind of highlight, and that can wait until it's missed.
@Observable
@MainActor
final class PreviewFind {
    var isPresented = false
    var query = "" {
        didSet { if query != oldValue { recompute() } }
    }
    /// Indices into the lines currently on screen.
    private(set) var matches: [Int] = []
    private(set) var current = 0

    @ObservationIgnored private var lines: [DiffLine] = []

    /// A preview that searches itself: a PDF, whose text is PDFKit's and
    /// not lines. Handed every query (an empty one too, to clear what it
    /// highlighted), it answers with `found`, and the matches are then its
    /// own, counted 0, 1, 2: `focusedLine` is the index of the one to show.
    /// Set by that preview's view, which may be made again; the lines are
    /// not searched while it is set.
    @ObservationIgnored private(set) var searcher: ((String) -> Void)? {
        didSet { if searcher != nil { lines = [] } }
    }
    /// Whose `searcher` it is: the view that set it last, which is the one
    /// to let go of it when it is taken down, and no other.
    @ObservationIgnored private weak var searcherOwner: AnyObject?

    /// `owner` searches what this find looks for, from now on.
    func search(by owner: AnyObject, _ searcher: @escaping (String) -> Void) {
        searcherOwner = owner
        self.searcher = searcher
    }

    /// `owner` is gone: its matches with it, unless another took over.
    func stopSearching(by owner: AnyObject) {
        guard searcherOwner === owner else { return }
        searcher = nil
        searcherOwner = nil
    }

    /// The count stopped at the most a searching preview counts.
    private(set) var hasMore = false

    /// How many matches a searching preview found for `query`, and whether
    /// it stopped counting there. One for a query typed over since is
    /// dropped: its search was overtaken.
    func found(_ count: Int, for query: String, more: Bool = false) {
        guard searcher != nil, query == self.query else { return }
        matches = Array(0..<count)
        current = min(current, max(0, count - 1))
        isSearching = false
        hasMore = more
    }

    /// The line the table should scroll to and select, or nil when there's
    /// nothing to point at.
    var focusedLine: Int? {
        matches.indices.contains(current) ? matches[current] : nil
    }

    /// A searching preview has the query and has not answered yet: no
    /// "No matches" for the moment a long PDF takes.
    private(set) var isSearching = false

    var summary: String {
        if query.isEmpty || isSearching { return "" }
        return matches.isEmpty ? "No matches" : "\(current + 1) of \(matches.count)\(hasMore ? "+" : "")"
    }

    /// The content changed under the search — a mode switch, or the file being
    /// rewritten while the bar is open. Re-run against what's there now rather
    /// than leaving matches pointing at lines that have moved.
    func update(lines: [DiffLine]) {
        guard searcher == nil else { return }
        guard lines.count != self.lines.count
                || zip(lines, self.lines).contains(where: { $0.text != $1.text })
        else { return }
        self.lines = lines
        recompute()
    }

    func next() {
        guard !matches.isEmpty else { return }
        current = (current + 1) % matches.count
    }

    func previous() {
        guard !matches.isEmpty else { return }
        current = (current - 1 + matches.count) % matches.count
    }

    func dismiss() {
        isPresented = false
        query = ""
    }

    private func recompute() {
        if let searcher {
            // Until the preview answers, nothing is counted for this query.
            matches = []
            hasMore = false
            if query.isEmpty { current = 0 }
            isSearching = !query.isEmpty
            searcher(query)
            return
        }
        guard !query.isEmpty else {
            matches = []
            current = 0
            return
        }
        let needle = query.lowercased()
        var found: [Int] = []
        for (index, line) in lines.enumerated() where line.text.lowercased().contains(needle) {
            found.append(index)
        }
        matches = found
        // Keep the reader near where they were rather than snapping to the top
        // of the file on every keystroke.
        current = min(current, max(0, found.count - 1))
    }
}
