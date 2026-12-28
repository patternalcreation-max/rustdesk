import UIKit

final class PrivacyCurtain {
  private weak var cover: UIView?

  func show(in window: UIWindow?) {
    guard let window = window,
          let host = window.rootViewController as? RuangFlutterViewController,
          host.ruang.shouldCover else { return }
    if let current = cover {
      window.bringSubviewToFront(current)
      return
    }
    let view = UIView(frame: window.bounds)
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.backgroundColor = UIColor(red: 0.035, green: 0.12, blue: 0.14, alpha: 1)
    view.isUserInteractionEnabled = false
    let title = UILabel(frame: view.bounds)
    title.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    title.textAlignment = .center
    title.text = "Ruang"
    title.textColor = .white
    title.font = .systemFont(ofSize: 30, weight: .semibold)
    view.addSubview(title)
    window.addSubview(view)
    cover = view
  }

  func hide() {
    cover?.removeFromSuperview()
    cover = nil
  }
}
