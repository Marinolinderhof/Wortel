import Foundation
import WebKit

/// A PDF from a server, read into a file of Wortel's own, so a browser tab
/// can show it as a file tab shows one (`BrowserPage.pdf`).
///
/// WebKit shows the PDF with its own plugin and gives the app no way to its
/// bytes but private calls, so the tab's web view fetches it once more, as
/// a download of its own (`download`): from the address the page loaded,
/// and only when what comes back is a PDF. A PDF a POST made stays
/// WebKit's to show, and is not marked up.
///
/// The files are in `…/Caches/<bundle id>/PDF/`, one per tab, written again
/// each time the page loads its PDF, and removed when the tab leaves it
/// or closes. One left by an app that quit is removed by the next sweep
/// (at launch, and whenever a tab makes a file), which skips the files
/// tabs are showing and any touched in the last hour.
enum BrowserPDF {
    /// The largest PDF fetched: past this, WebKit shows it alone.
    static let largest = 256 * 1024 * 1024

    static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "sh.wortel", isDirectory: true)
        .appendingPathComponent("PDF", isDirectory: true)

    /// The names of the files tabs have made and not yet let go of. Names,
    /// not paths: a folder's path can be spelled two ways (`/var` and
    /// `/private/var`), and a sweep that compared paths removed a file a
    /// tab held (found in its test, 2026-11-27).
    @MainActor private static var open: Set<String> = []

    /// Whether two addresses are the same PDF: a fragment (`#page=3`) is a
    /// place in it, not another one.
    static func same(_ a: URL, _ b: URL) -> Bool {
        func bare(_ url: URL) -> String {
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            parts?.fragment = nil
            return parts?.string ?? url.absoluteString
        }
        return bare(a) == bare(b)
    }

    /// Whether a browser tab's PDF at `address` is shown in Wortel's own
    /// view as soon as it loads: one on this Mac, a file or a server of its
    /// own (`localhost`, `*.localhost`, `127.x.x.x`, `::1`), which is the
    /// work an agent is doing. A PDF from anywhere else stays in WebKit's
    /// viewer, which reads it in WebKit's sandboxed process, and comes into
    /// Wortel's, read by PDFKit in the app itself, only when the person asks
    /// to mark it up. Covering every PDF a page loads put any website's PDF
    /// before PDFKit in the process that holds the terminals (security
    /// review, 2026-11-29).
    static func coversByItself(_ address: URL) -> Bool {
        if address.isFileURL { return true }
        guard let scheme = address.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = address.host()?.lowercased(), !host.isEmpty else { return false }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host == "localhost" || host.hasSuffix(".localhost") || host == "::1" { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127" && parts.allSatisfy { UInt8($0) != nil }
    }

    /// The page a PDF's address opens on (`#page=40`), as browsers read it.
    static func page(in address: URL) -> Int? {
        guard let fragment = address.fragment else { return nil }
        for part in fragment.split(separator: "&") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2, pair[0].lowercased() == "page", let page = Int(pair[1]), page >= 1 { return page }
        }
        return nil
    }

    /// A file for one tab's PDF. Making one is also when files no tab holds
    /// any more are swept: an app left running for weeks has no launch.
    @MainActor
    static func newFile() -> URL {
        let file = folder.appendingPathComponent("\(UUID().uuidString).pdf")
        open.insert(file.lastPathComponent)
        let keeping = open
        DispatchQueue.global(qos: .utility).async { sweep(keeping: keeping) }
        return file
    }

    @MainActor
    static func remove(_ file: URL) {
        open.remove(file.lastPathComponent)
        try? FileManager.default.removeItem(at: file)
    }

    /// Remove every file here no tab holds, untouched for an hour: one an
    /// app that quit left behind. Only `.pdf` files directly in the folder,
    /// and the `.part` files of downloads cut short, which are all this
    /// ever writes.
    nonisolated static func sweep(keeping: Set<String>, now: Date = Date(), in folder: URL = folder) {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return }
        for file in names where ["pdf", "part"].contains(file.pathExtension)
            && !keeping.contains(file.lastPathComponent) {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            guard let modified, now.timeIntervalSince(modified) > 60 * 60 else { continue }
            try? files.removeItem(at: file)
        }
    }

    /// Fetch the PDF at `address` into `file` through `webView`'s own
    /// networking, as a download the person never sees: the page's
    /// cookies as WebKit scopes them, its redirects, its user agent, and
    /// the exemptions WebKit has from App Transport Security that the
    /// app's own `URLSession` does not (a plain-http `shop.test` failed
    /// there before any request, -1022; found in review, 2026-11-27).
    /// Only a PDF is kept: refused at once when the server says it is
    /// something else or larger than `most`, cancelled when more than
    /// that arrives, and written over `file` in one move, so its preview
    /// never reads half of one. False for anything else.
    @MainActor
    static func download(_ address: URL, in webView: WKWebView, to file: URL, most: Int = largest) async -> Bool {
        // A server's only: a `file:` PDF is read where it is, and WebKit's
        // network process may not read a file the page was not given.
        guard let scheme = address.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        let fetch = Fetch(file: file, most: most)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                fetch.finish = { continuation.resume(returning: $0) }
                webView.startDownload(using: URLRequest(url: address)) { download in
                    fetch.start(download)
                }
            }
        } onCancel: {
            Task { @MainActor in fetch.cancel() }
        }
    }

    /// One download, from its answer to its file. Main actor throughout:
    /// WebKit calls its delegate there.
    @MainActor
    private final class Fetch: NSObject, WKDownloadDelegate {
        let file: URL
        let most: Int
        var finish: ((Bool) -> Void)?
        private var download: WKDownload?
        private var part: URL?
        private var watch: NSKeyValueObservation?
        private var cancelled = false
        /// Kept until it finishes: a download holds its delegate weakly.
        private static var running: Set<Fetch> = []

        init(file: URL, most: Int) {
            self.file = file
            self.most = most
        }

        func start(_ download: WKDownload) {
            Self.running.insert(self)
            self.download = download
            download.delegate = self
            if cancelled { download.cancel { _ in } }
            watch = download.progress.observe(\.completedUnitCount) { [weak self] progress, _ in
                let done = progress.completedUnitCount
                Task { @MainActor in
                    guard let self, done > Int64(self.most) else { return }
                    _ = await self.download?.cancel()
                }
            }
        }

        func cancel() {
            cancelled = true
            download?.cancel { _ in }
        }

        private func end(_ kept: Bool) {
            watch = nil
            if !kept, let part { try? FileManager.default.removeItem(at: part) }
            let finish = finish
            self.finish = nil
            finish?(kept)
            Self.running.remove(self)
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                      suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard !cancelled, (200..<300).contains(status), response.mimeType?.lowercased() == "application/pdf",
                  response.expectedContentLength <= Int64(most) else { return completionHandler(nil) }
            let folder = file.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // WebKit refuses a destination that exists.
            let part = folder.appendingPathComponent("\(UUID().uuidString).part")
            self.part = part
            completionHandler(part)
        }

        func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse,
                      newRequest request: URLRequest, decisionHandler: @escaping (WKDownload.RedirectPolicy) -> Void) {
            // As the page's own load followed it: WebKit gives each host
            // only its own cookies.
            decisionHandler(.allow)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let part, let handle = try? FileHandle(forReadingFrom: part) else { return end(false) }
            let head = (try? handle.read(upToCount: 1024)) ?? Data()
            try? handle.close()
            let size = (try? part.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
            // A PDF says so in its first kilobyte, whatever the server says.
            guard head.range(of: Data("%PDF-".utf8)) != nil, size <= most else { return end(false) }
            // One move over the file its preview watches.
            guard rename(part.path, file.path) == 0 else { return end(false) }
            self.part = nil
            end(true)
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            end(false)
        }
    }
}
