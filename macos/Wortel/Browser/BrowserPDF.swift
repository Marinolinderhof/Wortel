import Foundation
import WebKit

/// A PDF from a server, read into a file of Wortel's own, so a browser tab
/// can show it as a file tab shows one (`BrowserPage.pdf`).
///
/// WebKit shows the PDF with its own plugin and gives the app no way to its
/// bytes but private calls, so it is fetched once more: from the address
/// the page loaded, with the page's own cookies, and only when what comes
/// back is a PDF. A PDF that only a POST or a session the cookies do not
/// carry would give back stays WebKit's to show, and is not marked up.
///
/// The files are in `…/Caches/<bundle id>/PDF/`, one per tab, written again
/// each time the page loads its PDF, and removed when the tab leaves it
/// or closes. One left by an app that quit is removed by the next sweep,
/// which skips the files tabs are showing.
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
    /// which are all this ever writes.
    nonisolated static func sweep(keeping: Set<String>, now: Date = Date(), in folder: URL = folder) {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return }
        for file in names where file.pathExtension == "pdf" && !keeping.contains(file.lastPathComponent) {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            guard let modified, now.timeIntervalSince(modified) > 60 * 60 else { continue }
            try? files.removeItem(at: file)
        }
    }

    /// The PDF at `address`, with `cookies` as the page has them, or nil
    /// for anything that is not one.
    /// `configure` and `most` are for the tests, which answer for the
    /// server.
    static func fetch(_ address: URL, cookies: [HTTPCookie], most: Int = largest,
                      configure: (URLSessionConfiguration) -> Void = { _ in }) async -> Data? {
        guard let scheme = address.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configure(configuration)
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        configuration.httpCookieStorage = nil
        var request = URLRequest(url: address)
        request.httpShouldHandleCookies = false
        for (field, value) in HTTPCookie.requestHeaderFields(with: sent(cookies, to: address)) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        guard let (data, response) = await Capped.load(request, configuration: configuration, most: most),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.mimeType?.lowercased() == "application/pdf",
              // A PDF says so in its first kilobyte, whatever the server says.
              data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
        else { return nil }
        return data
    }

    /// A load that stops at `most` bytes: refused at once when the server
    /// says it is larger, and cancelled when more than that arrives. Not a
    /// load read whole and measured after, which holds all of whatever a
    /// server sends (found in review, 2026-11-27).
    private final class Capped: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        // Touched only on the session's delegate queue, one call at a time.
        private let most: Int
        private var data = Data()
        private var response: URLResponse?
        private var finish: ((Data, URLResponse)?) -> Void

        private init(most: Int, finish: @escaping ((Data, URLResponse)?) -> Void) {
            self.most = most
            self.finish = finish
        }

        static func load(_ request: URLRequest, configuration: URLSessionConfiguration,
                         most: Int) async -> (Data, URLResponse)? {
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let running = Running()
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    let capped = Capped(most: most) { continuation.resume(returning: $0) }
                    let session = URLSession(configuration: configuration, delegate: capped, delegateQueue: queue)
                    let task = session.dataTask(with: request)
                    running.start(task)
                    session.finishTasksAndInvalidate()
                }
            } onCancel: { running.cancel() }
        }

        /// The task, for a cancel that may come from any thread, before it
        /// starts or after.
        private final class Running: @unchecked Sendable {
            private let lock = NSLock()
            private var task: URLSessionDataTask?
            private var cancelled = false

            func start(_ task: URLSessionDataTask) {
                lock.lock()
                self.task = task
                let cancelled = cancelled
                lock.unlock()
                if cancelled { task.cancel() } else { task.resume() }
            }

            func cancel() {
                lock.lock()
                cancelled = true
                let task = task
                lock.unlock()
                task?.cancel()
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            if response.expectedContentLength > Int64(most) { return completionHandler(.cancel) }
            self.response = response
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            self.data.append(data)
            if self.data.count > most {
                self.data = Data()
                dataTask.cancel()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let answer = error == nil ? response.map { (data, $0) } : nil
            let finish = self.finish
            self.finish = { _ in }
            finish(answer)
        }
    }

    /// The page's cookies a browser would send to `address`, and no others:
    /// by domain, path, whether it is https, and not run out. Matched here:
    /// a cookie storage made for one request kept nothing (2026-11-27).
    static func sent(_ cookies: [HTTPCookie], to address: URL, now: Date = Date()) -> [HTTPCookie] {
        guard let host = address.host()?.lowercased() else { return [] }
        let path = address.path.isEmpty ? "/" : address.path
        let secure = address.scheme?.lowercased() == "https"
        return cookies.filter { cookie in
            if let expires = cookie.expiresDate, expires < now { return false }
            if cookie.isSecure, !secure { return false }
            var domain = cookie.domain.lowercased()
            let anySub = domain.hasPrefix(".")
            if anySub { domain.removeFirst() }
            guard host == domain || (host.hasSuffix("." + domain)) else { return false }
            let prefix = cookie.path.isEmpty ? "/" : cookie.path
            guard path == prefix || path.hasPrefix(prefix.hasSuffix("/") ? prefix : prefix + "/") else { return false }
            return true
        }
    }

    /// Write a fetched PDF, whole or not at all: its preview watches the
    /// file, and must never read half of one.
    static func write(_ data: Data, to file: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
