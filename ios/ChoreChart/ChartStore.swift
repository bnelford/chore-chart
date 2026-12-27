import Foundation

/// The chart's settings: the same JSON object the Node server reads and writes.
typealias ChartConfig = [String: Any]

func isSame(_ a: ChartConfig, _ b: ChartConfig) -> Bool {
    NSDictionary(dictionary: a).isEqual(to: b)
}

/// A chart saved as a JSON file in Application Support. Unlike web view storage,
/// this can't be evicted by WebKit, and it is included in device backups.
struct ChartFile {
    let url: URL

    /// The chart used when no server is set.
    static let onDevice = ChartFile(url: .applicationSupportDirectory.appendingPathComponent("chart.json"))
    /// The last chart seen on the server, for when the server can't be reached.
    static let serverCopy = ChartFile(url: .applicationSupportDirectory.appendingPathComponent("server-copy.json"))

    /// Returns nil only when nothing has been saved yet. An existing file that
    /// can't be read throws, so the caller never mistakes it for a new chart
    /// and overwrites it.
    func load() throws -> ChartConfig? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        guard let config = try JSONSerialization.jsonObject(with: data) as? ChartConfig else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return config
    }

    func save(_ config: ChartConfig) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: config).write(to: url, options: .atomic)
    }

    func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}

/// A self-hosted chore chart server (server/index.js).
struct ChartServer: Equatable {
    let url: URL

    private static let defaultsKey = "serverURL"
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        return URLSession(configuration: configuration)
    }()

    /// The server chosen in the planner, or nil to keep the chart on this device.
    static var saved: ChartServer? {
        get { UserDefaults.standard.url(forKey: defaultsKey).map(ChartServer.init(url:)) }
        set { UserDefaults.standard.set(newValue?.url, forKey: defaultsKey) }
    }

    init(url: URL) { self.url = url }

    /// Accepts what people type: "192.168.1.20:53123" as well as a full URL.
    init?(address: String) {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text.contains("://") ? text : "http://" + text),
              ["http", "https"].contains(url.scheme?.lowercased()),
              url.host?.isEmpty == false else { return nil }
        self.url = url
    }

    var address: String { url.absoluteString }
    private var endpoint: URL { url.appendingPathComponent("api/config") }

    func load() async throws -> ChartConfig {
        let (data, response) = try await Self.session.data(from: endpoint)
        try Self.check(response)
        guard let config = try? JSONSerialization.jsonObject(with: data) as? ChartConfig,
              config["peopleText"] is String else { throw ServerError.notAChart }
        return config
    }

    func save(_ config: ChartConfig) async throws {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: config)
        let (_, response) = try await Self.session.data(for: request)
        try Self.check(response)
    }

    private static func check(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw ServerError.status(status) }
    }
}

enum ServerError: LocalizedError {
    case notAChart
    case status(Int)

    var errorDescription: String? {
        switch self {
        case .notAChart: return "Something answered at that address, but it isn’t a chore chart server."
        case .status(let code): return "The server answered with error \(code)."
        }
    }
}
