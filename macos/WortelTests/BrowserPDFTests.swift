import Network
import WebKit
import XCTest

/// A server's PDF, fetched for a browser tab to show as a file tab does
/// (`BrowserPDF`), through a real web view's own download.
@MainActor
final class BrowserPDFTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("wortel-pdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private let pdf = Data("%PDF-1.7\n1 0 obj << >> endobj\ntrailer << >>\n%%EOF\n".utf8)

    /// A server on this Mac that answers each path as told and keeps the
    /// requests it was sent: WebKit's network process does its own
    /// fetching, so nothing in this process can answer for it.
    final class Server: @unchecked Sendable {
        struct Reply { var status = 200; var type = "application/pdf"; var body = Data(); var headers: [String: String] = [:] }
        private let listener: NWListener
        private let lock = NSLock()
        private var replies: [String: Reply] = [:]
        private var seen: [String] = []
        var port: UInt16 { listener.port?.rawValue ?? 0 }

        init() throws {
            listener = try NWListener(using: .tcp, on: .any)
            let ready = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
            listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
            listener.start(queue: .global())
            _ = ready.wait(timeout: .now() + 5)
        }

        func url(_ path: String, host: String = "127.0.0.1") -> URL { URL(string: "http://\(host):\(port)\(path)")! }
        func answer(_ path: String, with reply: Reply) { lock.withLock { replies[path] = reply } }
        var requests: [String] { lock.withLock { seen } }
        func stop() { listener.cancel() }

        private func serve(_ connection: NWConnection) {
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [unowned self] data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                let reply = lock.withLock { () -> Reply in
                    seen.append(request)
                    return replies[path] ?? Reply(status: 404, type: "text/plain")
                }
                var head = "HTTP/1.1 \(reply.status) X\r\nContent-Type: \(reply.type)\r\nContent-Length: \(reply.body.count)\r\nConnection: close\r\n"
                for (name, value) in reply.headers { head += "\(name): \(value)\r\n" }
                connection.send(content: Data((head + "\r\n").utf8) + reply.body, completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
    }

    /// A web view of its own, whose page was given a session cookie by
    /// the server, as a sign-in gives one.
    private func signedIn(at server: Server) async throws -> WKWebView {
        server.answer("/signin", with: .init(type: "text/html", body: Data("<p>in</p>".utf8),
                                             headers: ["Set-Cookie": "session=abc; Path=/"]))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.load(URLRequest(url: server.url("/signin")))
        let end = Date().addingTimeInterval(5)
        repeat {
            try await Task.sleep(for: .milliseconds(20))
        } while (webView.isLoading || webView.url == nil) && Date() < end
        let cookies = await configuration.websiteDataStore.httpCookieStore.allCookies()
        XCTAssertTrue(cookies.contains { $0.name == "session" }, "the page was given no cookie")
        return webView
    }

    func testAPDFIsDownloadedOverTheFileInOneMoveWithThePagesCookies() async throws {
        let server = try Server()
        defer { server.stop() }
        server.answer("/invoice.pdf", with: .init(body: pdf))
        let webView = try await signedIn(at: server)
        let file = folder.appendingPathComponent("cover.pdf")
        try Data("the last one".utf8).write(to: file)

        let fetched = await BrowserPDF.download(server.url("/invoice.pdf"), in: webView, to: file)
        XCTAssertTrue(fetched)
        XCTAssertEqual(try Data(contentsOf: file), pdf)
        XCTAssertTrue(server.requests.last?.contains("Cookie: session=abc") == true, server.requests.last ?? "")
        // No part of a download is left beside it.
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["cover.pdf"])
    }

    /// A redirect to another host: followed as WebKit follows one, and the
    /// page's cookies are not sent there.
    func testARedirectElsewhereCarriesNoCookies() async throws {
        let server = try Server()
        defer { server.stop() }
        server.answer("/export.pdf", with: .init(status: 302, type: "text/plain",
                                                 headers: ["Location": server.url("/real.pdf", host: "localhost").absoluteString]))
        server.answer("/real.pdf", with: .init(body: pdf))
        let webView = try await signedIn(at: server)
        let file = folder.appendingPathComponent("cover.pdf")
        let fetched = await BrowserPDF.download(server.url("/export.pdf"), in: webView, to: file)
        XCTAssertTrue(fetched)
        let second = try XCTUnwrap(server.requests.last)
        XCTAssertTrue(second.hasPrefix("GET /real.pdf"), second)
        XCTAssertFalse(second.contains("session=abc"), second)
    }

    func testAnythingButAPDFIsNotKept() async throws {
        let server = try Server()
        defer { server.stop() }
        let file = folder.appendingPathComponent("cover.pdf")
        // A sign-in page where the PDF was, as a session that ran out gives.
        server.answer("/a.pdf", with: .init(type: "text/html", body: Data("<html>Sign in</html>".utf8)))
        // A server that calls anything a PDF.
        server.answer("/b.pdf", with: .init(body: Data("<html>Sign in</html>".utf8)))
        server.answer("/c.pdf", with: .init(status: 500, body: pdf))
        for path in ["/a.pdf", "/b.pdf", "/c.pdf", "/missing.pdf"] {
            let fetched = await BrowserPDF.download(server.url(path), in: WKWebView(), to: file)
            XCTAssertFalse(fetched, path)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [], "a part was left")
        // Not from a server.
        let local = await BrowserPDF.download(URL(fileURLWithPath: "/tmp/a.pdf"), in: WKWebView(), to: file)
        XCTAssertFalse(local)
    }

    func testAPDFLargerThanAllowedIsNotKept() async throws {
        let server = try Server()
        defer { server.stop() }
        // Its length is said, so it is refused before its body comes. The
        // cancel as the bytes pass the most (a chunked reply) is not
        // reached by this server.
        server.answer("/big.pdf", with: .init(body: pdf))
        let file = folder.appendingPathComponent("cover.pdf")
        let small = await BrowserPDF.download(server.url("/big.pdf"), in: WKWebView(), to: file, most: 10)
        XCTAssertFalse(small)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [], "a part was left")
    }

    func testAnAddressCanNameThePageToOpenOn() throws {
        func page(_ address: String) throws -> Int? { BrowserPDF.page(in: try XCTUnwrap(URL(string: address))) }
        XCTAssertEqual(try page("https://example.com/spec.pdf#page=40"), 40)
        XCTAssertEqual(try page("https://example.com/spec.pdf#zoom=100&page=3"), 3)
        XCTAssertNil(try page("https://example.com/spec.pdf#nameddest=intro"))
        XCTAssertNil(try page("https://example.com/spec.pdf#page=0"))
        XCTAssertNil(try page("https://example.com/spec.pdf"))
    }

    func testALinkInAPDFNeverRunsAnything() throws {
        let web = try XCTUnwrap(URL(string: "https://example.com/paper"))
        XCTAssertEqual(PDFLink.decide(web), .web(web))
        let script = URL(fileURLWithPath: "/tmp/run.command")
        XCTAssertEqual(PDFLink.decide(script), .reveal(script))
        for other in ["vscode://file/x", "mailto:a@example.com", "javascript:alert(1)", "x-apple.systempreferences:"] {
            XCTAssertEqual(PDFLink.decide(try XCTUnwrap(URL(string: other))), PDFLink.none, other)
        }
    }

    /// Only a PDF on this Mac is shown in Wortel's view by itself; one from
    /// any other site stays in WebKit's sandboxed viewer until it is marked
    /// up.
    func testOnlyAPDFOnThisMacIsCoveredByItself() throws {
        for local in ["http://localhost:3000/invoice.pdf", "https://app.localhost/a.pdf", "http://127.0.0.1:8000/a.pdf",
                      "http://127.4.5.6/a.pdf", "http://[::1]:5173/a.pdf", "HTTP://LOCALHOST/a.pdf"] {
            XCTAssertTrue(BrowserPDF.coversByItself(try XCTUnwrap(URL(string: local))), local)
        }
        XCTAssertTrue(BrowserPDF.coversByItself(URL(fileURLWithPath: "/tmp/report.pdf")))
        for remote in ["https://example.com/a.pdf", "http://192.168.1.4/a.pdf", "http://10.0.0.2/a.pdf",
                       "http://localhost.example.com/a.pdf", "http://127.0.0.1.example.com/a.pdf",
                       "http://notlocalhost/a.pdf", "http://128.0.0.1/a.pdf", "ftp://localhost/a.pdf"] {
            XCTAssertFalse(BrowserPDF.coversByItself(try XCTUnwrap(URL(string: remote))), remote)
        }
    }

    func testAFragmentIsAPlaceInThePDFNotAnotherOne() throws {
        let address = try XCTUnwrap(URL(string: "http://localhost:4000/invoice.pdf"))
        let page3 = try XCTUnwrap(URL(string: "http://localhost:4000/invoice.pdf#page=3"))
        XCTAssertTrue(BrowserPDF.same(address, page3))
        XCTAssertFalse(BrowserPDF.same(address, try XCTUnwrap(URL(string: "http://localhost:4000/invoice.pdf?v=2"))))
        XCTAssertFalse(BrowserPDF.same(address, try XCTUnwrap(URL(string: "http://localhost:4000/other.pdf"))))
    }

    func testTheSweepRemovesOnlyOldPDFsNoTabHolds() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wortel-pdf-sweep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = Date().addingTimeInterval(-2 * 60 * 60)
        func make(_ name: String, at date: Date) throws -> URL {
            let url = folder.appendingPathComponent(name)
            try Data("%PDF-".utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
            return url
        }
        let left = try make("left.pdf", at: old)
        let held = try make("held.pdf", at: old)
        let recent = try make("recent.pdf", at: Date())
        let other = try make("notes.txt", at: old)
        BrowserPDF.sweep(keeping: [held.lastPathComponent], in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: left.path))
        for kept in [held, recent, other] { XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path), kept.lastPathComponent) }
    }
}
