import XCTest

/// A server's PDF, fetched for a browser tab to show as a file tab does
/// (`BrowserPDF`).
final class BrowserPDFTests: XCTestCase {
    /// Answers for the server: what the request carried, and a reply.
    final class Server: URLProtocol {
        nonisolated(unsafe) static var reply: (type: String, body: Data, status: Int) = ("application/pdf", Data(), 200)
        nonisolated(unsafe) static var cookie: String?

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.cookie = request.value(forHTTPHeaderField: "Cookie")
            let response = HTTPURLResponse(url: request.url!, statusCode: Self.reply.status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": Self.reply.type])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.reply.body)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private let address = URL(string: "http://localhost:4000/invoice.pdf")!
    private let pdf = Data("%PDF-1.7\n1 0 obj << >> endobj\n%%EOF\n".utf8)

    private func fetch(cookies: [HTTPCookie] = []) async -> Data? {
        await BrowserPDF.fetch(address, cookies: cookies) { $0.protocolClasses = [Server.self] }
    }

    func testAPDFIsFetchedWithThePagesCookies() async throws {
        Server.reply = ("application/pdf", pdf, 200)
        let session = try XCTUnwrap(HTTPCookie(properties: [
            .name: "session", .value: "abc", .domain: "localhost", .path: "/",
        ]))
        let elsewhere = try XCTUnwrap(HTTPCookie(properties: [
            .name: "other", .value: "x", .domain: "example.com", .path: "/",
        ]))
        let data = await fetch(cookies: [session, elsewhere])
        XCTAssertEqual(data, pdf)
        XCTAssertEqual(Server.cookie, "session=abc")
    }

    func testOnlyTheCookiesABrowserWouldSendAreSent() throws {
        func cookie(_ name: String, domain: String, path: String = "/", secure: Bool = false,
                    expires: Date? = nil) throws -> HTTPCookie {
            var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "1", .domain: domain, .path: path]
            if secure { properties[.secure] = "TRUE" }
            if let expires { properties[.expires] = expires }
            return try XCTUnwrap(HTTPCookie(properties: properties))
        }
        let all = [
            try cookie("here", domain: "app.example.com"),
            try cookie("parent", domain: ".example.com"),
            try cookie("other", domain: "example.org"),
            try cookie("lookalike", domain: "pp.example.com"),
            try cookie("reports", domain: "app.example.com", path: "/reports"),
            try cookie("admin", domain: "app.example.com", path: "/admin"),
            try cookie("secure", domain: "app.example.com", secure: true),
            try cookie("old", domain: "app.example.com", expires: Date(timeIntervalSinceNow: -60)),
        ]
        let plain = try XCTUnwrap(URL(string: "http://app.example.com/reports/q3.pdf"))
        XCTAssertEqual(BrowserPDF.sent(all, to: plain).map(\.name), ["here", "parent", "reports"])
        let https = try XCTUnwrap(URL(string: "https://app.example.com/reports/q3.pdf"))
        XCTAssertEqual(BrowserPDF.sent(all, to: https).map(\.name), ["here", "parent", "reports", "secure"])
    }

    func testAnythingButAPDFIsNotFetched() async {
        // A sign-in page where the PDF was, as a session that ran out gives.
        Server.reply = ("text/html", Data("<html>Sign in</html>".utf8), 200)
        let html = await fetch()
        XCTAssertNil(html)
        // A server that calls anything a PDF.
        Server.reply = ("application/pdf", Data("<html>Sign in</html>".utf8), 200)
        let lie = await fetch()
        XCTAssertNil(lie)
        Server.reply = ("application/pdf", pdf, 404)
        let missing = await fetch()
        XCTAssertNil(missing)
        // Not from a server at all.
        let file = await BrowserPDF.fetch(URL(fileURLWithPath: "/tmp/a.pdf"), cookies: [])
        XCTAssertNil(file)
    }

    func testAPDFLargerThanAllowedIsNotHeld() async {
        // No length said: stopped as the bytes pass the most allowed.
        Server.reply = ("application/pdf", pdf, 200)
        let small = await BrowserPDF.fetch(address, cookies: [], most: 10) { $0.protocolClasses = [Server.self] }
        XCTAssertNil(small)
        let enough = await BrowserPDF.fetch(address, cookies: [], most: pdf.count) { $0.protocolClasses = [Server.self] }
        XCTAssertEqual(enough, pdf)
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

    func testAFragmentIsAPlaceInThePDFNotAnotherOne() throws {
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
