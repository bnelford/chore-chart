import SwiftUI

@main
struct ChoreChartApp: App {
    var body: some Scene {
        WindowGroup {
            ChartView().ignoresSafeArea()
        }
    }
}

private struct ChartView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> ChartViewController { ChartViewController() }
    func updateUIViewController(_ controller: ChartViewController, context: Context) {}
}
