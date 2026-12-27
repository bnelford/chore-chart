import UIKit

/// Continues the launch screen until the chart is ready. The icon sits exactly
/// where the launch screen (UILaunchScreen in Info.plist) puts it.
final class SplashView: UIView {
    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor(named: "LaunchBackground")

        let icon = UIImageView(image: UIImage(named: "LaunchIcon"))
        let label = UILabel()
        label.text = "Loading your chore chart…"
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textColor = .secondaryLabel
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()

        for subview in [icon, label, spinner] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
            subview.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 20),
            spinner.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 14),
        ])
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    func dismiss() {
        UIView.animate(withDuration: 0.25) { self.alpha = 0 } completion: { _ in self.removeFromSuperview() }
    }
}
