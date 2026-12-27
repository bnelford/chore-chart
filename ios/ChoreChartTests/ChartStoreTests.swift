import XCTest
@testable import ChoreChart

final class ChartFileTests: XCTestCase {
    private let file = ChartFile(url: FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).appendingPathComponent("chart.json"))

    override func tearDown() {
        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
    }

    func testNothingSavedYetIsNil() throws {
        XCTAssertNil(try file.load())
    }

    func testSavedChartLoadsBack() throws {
        let chart: ChartConfig = ["peopleText": "Zoë\nSam", "month": NSNull()]
        try file.save(chart)
        XCTAssertTrue(isSame(try XCTUnwrap(file.load()), chart))
    }

    /// Treating a damaged file as "nothing saved" would let a blank chart replace it.
    func testDamagedFileThrows() throws {
        try file.save([:])
        for contents in ["{ not json", "[1, 2]"] {
            try Data(contents.utf8).write(to: file.url)
            XCTAssertThrowsError(try file.load(), contents)
        }
    }
}

final class ChartServerTests: XCTestCase {
    private let server = ChartServer(address: "192.168.1.20:53123")!
    private let originalSession = ChartServer.session

    override func setUp() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        ChartServer.session = URLSession(configuration: configuration)
    }

    override func tearDown() {
        ChartServer.session = originalSession
        StubProtocol.respond = nil
    }

    func testAddresses() {
        XCTAssertEqual(ChartServer(address: " 192.168.1.20:53123 ")?.address, "http://192.168.1.20:53123")
        XCTAssertEqual(ChartServer(address: "chores.local")?.address, "http://chores.local")
        XCTAssertEqual(ChartServer(address: "https://chores.example.com/")?.address, "https://chores.example.com/")
        for bad in ["", "   ", "ftp://chores.local", "http://"] {
            XCTAssertNil(ChartServer(address: bad), bad)
        }
    }

    func testLoadsChart() async throws {
        StubProtocol.respond = { request in
            XCTAssertEqual(request.url?.absoluteString, "http://192.168.1.20:53123/api/config")
            return (200, #"{"peopleText":"Alex"}"#)
        }
        let chart = try await server.load()
        XCTAssertEqual(chart["peopleText"] as? String, "Alex")
    }

    func testRejectsAnythingThatIsNotAChart() async {
        for (status, body) in [(200, "<html>Router login</html>"), (200, "{}"), (500, #"{"peopleText":""}"#)] {
            StubProtocol.respond = { _ in (status, body) }
            do {
                _ = try await server.load()
                XCTFail("Accepted \(status) \(body)")
            } catch {
                XCTAssertTrue(error is ServerError, "\(error)")
            }
        }
    }

    func testSavePostsJSONAndReportsFailure() async throws {
        StubProtocol.respond = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            return (204, "")
        }
        try await server.save(["peopleText": "Alex"])

        StubProtocol.respond = { _ in (500, "") }
        do {
            try await server.save(["peopleText": "Alex"])
            XCTFail("A failed save was reported as saved")
        } catch {}
    }
}

/// Answers requests without a network.
private final class StubProtocol: URLProtocol {
    static var respond: ((URLRequest) -> (status: Int, body: String))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let (status, body) = Self.respond?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
