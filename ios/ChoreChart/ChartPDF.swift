import UIKit
import WebKit

/// Renders the page's print layout as a landscape letter PDF, shrunk to fit one page.
@MainActor
enum ChartPDF {
    private static let page = CGRect(x: 0, y: 0, width: 792, height: 612)

    static func render(_ webView: WKWebView) -> Data {
        // Lay out on ever larger paper of the same shape until one sheet holds
        // the month, then scale that sheet down to letter size.
        var scale: CGFloat = 1
        var renderer = makeRenderer(webView, scale: scale)
        while renderer.numberOfPages > 1, scale < 4 {
            scale += 0.1
            renderer = makeRenderer(webView, scale: scale)
        }
        let pageCount = renderer.numberOfPages
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            renderer.prepare(forDrawingPages: NSRange(location: 0, length: pageCount))
            for index in 0..<pageCount {
                context.beginPage()
                context.cgContext.scaleBy(x: 1 / scale, y: 1 / scale)
                renderer.drawPage(at: index, in: renderer.paperRect)
            }
        }
    }

    private static func makeRenderer(_ webView: WKWebView, scale: CGFloat) -> UIPrintPageRenderer {
        let renderer = PaperRenderer(paper: page.applying(CGAffineTransform(scaleX: scale, y: scale)), margin: 28 * scale)
        renderer.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)
        return renderer
    }
}

private final class PaperRenderer: UIPrintPageRenderer {
    private let paper: CGRect
    private let margin: CGFloat

    init(paper: CGRect, margin: CGFloat) {
        self.paper = paper
        self.margin = margin
        super.init()
    }

    override var paperRect: CGRect { paper }
    override var printableRect: CGRect { paper.insetBy(dx: margin, dy: margin) }
}
