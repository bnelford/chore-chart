import UIKit
import WebKit

/// Shows the bundled index.html and supplies the native features it needs.
final class ChartViewController: UIViewController {
    private var webView: WKWebView!
    private let splash = SplashView()

    private var server = ChartServer.saved
    /// What the page last loaded or saved.
    private var current: ChartConfig = [:]
    /// A change that hasn't reached the server yet.
    private var pending: ChartConfig?
    private var pushDelay: Task<Void, Never>?
    private var isPushing = false
    /// Showing the last copy because the server can't be reached. Saving it
    /// later could undo someone else's changes, so edits aren't kept.
    private var isOffline = false
    private var dayShown = Date()
    private var saveFailureShown = false

    override func viewDidLoad() {
        super.viewDidLoad()
        let page = UIColor(red: 0xF6 / 255, green: 0xF7 / 255, blue: 0xFB / 255, alpha: 1)
        view.backgroundColor = page

        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addScriptMessageHandler(WeakMessageHandler(self), contentWorld: .page, name: "app")
        // iPad defaults to desktop mode, which ignores the real width in Split View.
        configuration.defaultWebpagePreferences.preferredContentMode = .mobile
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = page
        webView.scrollView.keyboardDismissMode = .interactive

        for subview in [webView!, splash] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: safe.topAnchor),
            webView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            splash.topAnchor.constraint(equalTo: view.topAnchor),
            splash.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splash.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            splash.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(willEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        center.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)

        Task { await openChart() }
    }

    // MARK: Loading

    private func openChart() async {
        do {
            guard let server else { return show(try ChartFile.onDevice.load() ?? [:]) }
            do {
                show(try await server.load())
            } catch {
                guard let copy = try ChartFile.serverCopy.load() else { throw error }
                show(copy, offline: true)
            }
        } catch {
            // Don't open a blank chart: its first save would replace the real one.
            let alert = UIAlertController(title: "Can’t open your chore chart", message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Try Again", style: .default) { [weak self] _ in Task { await self?.openChart() } })
            if server != nil {
                alert.addAction(UIAlertAction(title: "Household Server…", style: .default) { [weak self] _ in self?.askForServer() })
            }
            present(alert, animated: true)
        }
    }

    private func show(_ config: ChartConfig, offline: Bool = false) {
        current = config
        isOffline = offline
        dayShown = Date()
        if server != nil, !offline { try? ChartFile.serverCopy.save(config) }

        var info = ["sharingStatus": "This chart is kept on this device only. Connect to a chore chart server to share it with the rest of the household."]
        if let server {
            info["sharingStatus"] = "Shared through \(server.address)"
            if offline {
                info["notice"] = "Can’t reach \(server.address). This is the last copy of the chart; changes won’t be saved."
            }
        }
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(Self.bridgeScript(config: config, info: info))
        let page = Self.resource("index", "html")
        webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    static func bridgeScript(config: ChartConfig, info: [String: Any]) -> WKUserScript {
        let bridge = try! String(contentsOf: resource("Bridge", "js"), encoding: .utf8)
        return WKUserScript(
            source: "(function () { 'use strict';\nconst SAVED = \(json(config));\nconst APP_INFO = \(json(info));\n\(bridge)\n})();",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
    }

    private static func json(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    static func resource(_ name: String, _ ext: String) -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            fatalError("\(name).\(ext) is missing from the app bundle")
        }
        return url
    }

    @objc private func willEnterForeground() {
        Task { await refresh() }
    }

    /// Picks up other people's changes, and moves on to the new day or month.
    private func refresh() async {
        guard webView.url != nil else { return }
        let isNewDay = !Calendar.current.isDateInToday(dayShown)
        if let server {
            await push()
            if let fresh = try? await server.load() {
                // An edit made while waiting wins; it is already on its way.
                guard server == self.server, pending == nil, !isPushing else { return }
                if isNewDay || isOffline || !isSame(fresh, current) { show(fresh) }
                return
            }
            guard pending == nil else { return }
        }
        if isNewDay { await openChart() }
    }

    // MARK: Saving

    private func save(_ config: ChartConfig) {
        guard !isSame(config, current) else { return }
        guard server != nil else {
            do {
                try ChartFile.onDevice.save(config)
                current = config
                saveFailureShown = false
            } catch {
                reportSaveFailure(error.localizedDescription)
            }
            return
        }
        guard !isOffline else {
            return reportSaveFailure("The server can’t be reached. Reopen the app when you’re back on the same network, then make the change again.")
        }
        current = config
        pending = config
        pushDelay?.cancel()
        pushDelay = Task { [weak self] in
            guard (try? await Task.sleep(nanoseconds: 500_000_000)) != nil else { return }
            // Separate task, so the next keystroke can't cancel a request midway.
            Task { await self?.push() }
        }
    }

    /// Sends pending changes one at a time, so an older one can't land last.
    private func push() async {
        guard let server, pending != nil, !isPushing else { return }
        isPushing = true
        let background = UIApplication.shared.beginBackgroundTask()
        defer {
            isPushing = false
            UIApplication.shared.endBackgroundTask(background)
        }
        do {
            while let config = pending {
                try await server.save(config)
                try? ChartFile.serverCopy.save(config)
                if let latest = pending, isSame(latest, config) { pending = nil }
            }
            saveFailureShown = false
        } catch {
            reportSaveFailure(error.localizedDescription + "\n\nKeep the app open; it tries again with your next change or when you come back to it.")
        }
    }

    @objc private func didEnterBackground() {
        pushDelay?.cancel()
        Task { await push() }
    }

    private func reportSaveFailure(_ message: String) {
        guard !saveFailureShown else { return }
        saveFailureShown = true
        showMessage("Your changes aren’t being saved", message)
    }

    // MARK: Household server

    private func askForServer(_ draft: String? = nil) {
        let alert = UIAlertController(
            title: "Household Server",
            message: "Enter the address you use to open the chore chart in a browser. Leave it blank to keep the chart on this device only.",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "192.168.1.20:53123"
            field.text = draft ?? self.server?.address
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            guard let self, self.webView.url == nil else { return }
            Task { await self.openChart() }
        })
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
            let text = alert?.textFields?.first?.text ?? ""
            Task { await self?.useServer(text) }
        })
        present(alert, animated: true)
    }

    private func useServer(_ text: String) async {
        await push()
        guard pending == nil else {
            return showMessage("Can’t switch yet", "Your latest changes haven’t reached the current server.")
        }
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            server = nil
            ChartServer.saved = nil
            ChartFile.serverCopy.delete()
            return await openChart()
        }
        do {
            guard let newServer = ChartServer(address: text) else { throw URLError(.badURL) }
            // Only switch once the server has answered with a chart.
            let config = try await newServer.load()
            server = newServer
            ChartServer.saved = newServer
            show(config)
        } catch {
            showMessage("Couldn’t connect", error.localizedDescription) { [weak self] in self?.askForServer(text) }
        }
    }

    // MARK: PDF and print

    private func export(name: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent((name as NSString).lastPathComponent)
        do {
            try ChartPDF.render(webView).write(to: url, options: .atomic)
        } catch {
            return showMessage("Couldn’t create the PDF", error.localizedDescription)
        }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        // iPad shows this as a popover, which needs an anchor.
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        present(sheet, animated: true)
    }

    private func printChart() {
        let info = UIPrintInfo.printInfo()
        info.jobName = "Chore Chart"
        info.outputType = .general
        info.orientation = .landscape
        let printer = UIPrintInteractionController()
        printer.printInfo = info
        printer.printingItem = ChartPDF.render(webView)
        if traitCollection.userInterfaceIdiom == .pad {
            let anchor = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            printer.present(from: anchor, in: view, animated: true)
        } else {
            printer.present(animated: true)
        }
    }

    private func showMessage(_ title: String, _ message: String, then done: @escaping () -> Void = {}) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done() })
        present(alert, animated: true)
    }
}

// MARK: - Messages from Bridge.js

extension ChartViewController: WKScriptMessageHandlerWithReply {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        let body = message.body as? [String: Any] ?? [:]
        switch body["type"] as? String {
        case "save":
            if let config = body["config"] as? ChartConfig { save(config) }
        case "export":
            if let name = body["name"] as? String { export(name: name) }
        case "print":
            printChart()
        case "ready":
            splash.dismiss()
        case "server":
            askForServer()
        default:
            break
        }
        replyHandler(nil, nil)
    }
}

/// WKUserContentController retains its handlers; this avoids a retain cycle.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
    private weak var target: WKScriptMessageHandlerWithReply?
    init(_ target: WKScriptMessageHandlerWithReply) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        guard let target else { return replyHandler(nil, nil) }
        target.userContentController(controller, didReceive: message, replyHandler: replyHandler)
    }
}

// MARK: - Navigation

extension ChartViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, !url.isFileURL else { return decisionHandler(.allow) }
        // Everything that isn't the bundled page opens outside the app.
        if action.navigationType == .linkActivated { UIApplication.shared.open(url) }
        decisionHandler(.cancel)
    }

    /// iOS can stop the page's process to free memory, which leaves a blank view.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        show(current, offline: isOffline)
    }
}
