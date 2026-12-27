import PDFKit
import WebKit
import XCTest
@testable import ChoreChart

/// Runs the bundled index.html with the real Bridge.js in a web view.
@MainActor
final class ChartPageTests: XCTestCase {
    private var webView: WKWebView!
    private var window: UIWindow!
    private let app = MessageRecorder()

    private let chart: ChartConfig = [
        "title": "Test House", "month": "2020-02", "viewMode": "calendar",
        "peopleText": "Ann\nBob\nCat",
        "weekdayChoresText": "Dishes\nLaundry\nTrash",
        "weekendAlternatesText": "Deep Clean\n\nWash Car",
        "rotationStartDate": "2020-01-01", "rotationDirection": "forward", "startingPerson": "Ann",
    ]

    private func open(_ config: ChartConfig, info: [String: Any] = [:], width: CGFloat = 390) {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addScriptMessageHandler(app, contentWorld: .page, name: "app")
        configuration.userContentController.addUserScript(ChartViewController.bridgeScript(config: config, info: info))
        let frame = CGRect(x: 0, y: 0, width: width, height: 800)
        webView = WKWebView(frame: frame, configuration: configuration)
        window = UIWindow(frame: frame)
        window.addSubview(webView)
        window.isHidden = false
        let page = ChartViewController.resource("index", "html")
        webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        webView = nil
    }

    private func js(_ expression: String) async throws -> Any? {
        try await webView.callAsyncJavaScript("return (\(expression))", contentWorld: .page)
    }

    private func waitUntil(_ expression: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<300 {
            if (try? await js("!!(\(expression))")) as? Bool == true { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTFail("Timed out waiting for: \(expression)", file: file, line: line)
        throw CancellationError()
    }

    /// Returns once the old page is gone, so later checks can't see it by mistake.
    private func reload() async throws {
        _ = try await js("window.isOldPage = true")
        app.isReady = false
        webView.reload()
        try await waitUntil("!window.isOldPage")
    }

    func testOpensOnThisMonthWithoutChangingTheSavedOne() async throws {
        open(chart)
        try await waitUntil("document.querySelector('[aria-current=date]')")
        let title = try await js("document.querySelector('h1').textContent") as? String
        XCTAssertEqual(title, "Test House")

        for _ in 0..<50 where app.saved.isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
        let saved = try XCTUnwrap(app.saved.last)
        XCTAssertTrue(isSame(saved, chart), "Opening the chart changed it: \(saved)")
    }

    func testBlankWeekendLineKeepsTheWeekdayChore() async throws {
        open(chart)
        try await waitUntil("document.querySelector('.calendar-grid')")
        // The seventh cell of each week is a Saturday.
        let chores = try await js("""
            [...[...document.querySelectorAll('.calendar-cell')]
              .filter((cell, i) => i % 7 === 6 && !cell.classList.contains('is-outside'))[0]
              .querySelectorAll('.badge')].map(badge => badge.textContent).sort()
            """) as? [String]
        XCTAssertEqual(chores, ["Deep Clean", "Laundry", "Wash Car"])
    }

    func testOfflineNoticeIsShown() async throws {
        open(chart, info: ["notice": "Can’t reach the server"])
        try await waitUntil("document.querySelector('.app-notice')?.textContent.includes('reach the server')")
    }

    func testEveryWidthShowsSevenDayWeeksWithoutSideScrolling() async throws {
        for width in [320, 390, 720, 721, 744, 1024] {
            open(chart, width: CGFloat(width))
            try await waitUntil("document.querySelector('.calendar-grid')")
            let columns = try await js("""
                new Set([...document.querySelectorAll('.calendar-cell')].map(c => Math.round(c.getBoundingClientRect().left))).size
                """) as? Int
            XCTAssertEqual(columns, 7, "at width \(width)")
            let overflow = try await js("""
                (w => w.scrollWidth - w.clientWidth)(document.querySelector('.calendar-wrapper'))
                """) as? Int
            XCTAssertEqual(overflow, 0, "at width \(width)")
        }
    }

    func testTappingADayOnAPhoneShowsItsChores() async throws {
        open(chart)
        try await waitUntil("document.querySelector('.day-detail')")
        // The first Saturday of the month, as in the test above.
        _ = try await js("""
            [...document.querySelectorAll('.calendar-cell')]
              .filter((cell, i) => i % 7 === 6 && !cell.classList.contains('is-outside'))[0]
              .querySelector('.calendar-day-button').click()
            """)
        try await waitUntil("document.querySelector('.day-detail h3').textContent.includes('Saturday')")
        let chores = try await js("[...document.querySelectorAll('.day-detail .badge')].map(b => b.textContent).sort()") as? [String]
        XCTAssertEqual(chores, ["Deep Clean", "Laundry", "Wash Car"])
        let height = try await js("document.querySelector('.day-detail').offsetHeight") as? Int
        XCTAssertGreaterThan(try XCTUnwrap(height), 0)
    }

    func testTourRunsOnceAndCoversEveryStep() async throws {
        open(chart)
        try await waitUntil("document.querySelector('.calendar-grid')")
        _ = try await js("localStorage.removeItem('chore-chart-tour-done')")
        try await reload()
        try await waitUntil("document.querySelector('.tour-card')")
        XCTAssertTrue(app.isReady, "The splash screen would still be up")

        var steps = 1
        while try await js("document.querySelector('.tour-card .primary').textContent") as? String == "Next" {
            _ = try await js("document.querySelector('.tour-card .primary').click()")
            steps += 1
            try await waitUntil("document.querySelector('.tour-card .helper').textContent.startsWith('\(steps) of')")
            // Every step but the first and last points at something on the page.
            if try await js("document.querySelector('.tour-card .primary').textContent") as? String == "Next" {
                try await waitUntil("document.querySelector('.tour-spotlight')")
            }
        }
        XCTAssertEqual(steps, 9)
        _ = try await js("document.querySelector('.tour-card .primary').click()")
        try await waitUntil("!document.querySelector('.tour')")

        try await reload()
        for _ in 0..<300 where !app.isReady { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(app.isReady)
        try await waitUntil("document.querySelector('.calendar-grid')")
        let returned = try await js("!!document.querySelector('.tour')") as? Bool
        XCTAssertEqual(returned, false)
    }

    func testPrintLayoutFitsOneLandscapeLetterPage() async throws {
        open(chart)
        try await waitUntil("document.querySelector('.calendar-grid')")
        var pdf: Data?
        app.onPrint = { [unowned self] in pdf = ChartPDF.render(webView) }
        _ = try await js("[...document.querySelectorAll('button')].find(b => b.textContent === 'Print').click()")
        for _ in 0..<100 where pdf == nil { try await Task.sleep(nanoseconds: 100_000_000) }

        let document = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(pdf)))
        XCTAssertEqual(document.pageCount, 1)
        XCTAssertEqual(document.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 792, height: 612))
        let text = document.string ?? ""
        for expected in ["Test House", "Ann", "Laundry"] { XCTAssertTrue(text.contains(expected), "No \(expected) in: \(text)") }
    }
}

/// Stands in for ChartViewController at the other end of the bridge.
private final class MessageRecorder: NSObject, WKScriptMessageHandlerWithReply {
    var saved: [ChartConfig] = []
    var onPrint: () -> Void = {}
    var isReady = false

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        let body = message.body as? [String: Any] ?? [:]
        if let config = body["config"] as? ChartConfig { saved.append(config) }
        if body["type"] as? String == "print" { onPrint() }
        if body["type"] as? String == "ready" { isReady = true }
        replyHandler(nil, nil)
    }
}
