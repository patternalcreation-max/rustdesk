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

/// Local iPad presentation policy. A reveal applies only to the current
/// recording. Ending the session always clears both kinds of cover.
struct CapturePolicy {
  private var active = false
  private var automatic = false
  private var manual = false
  private var exception = false
  var covered: Bool { active && (manual || (automatic && !exception)) }

  mutating func update(active: Bool, enabled: Bool, sharing: Bool) {
    self.active = active
    automatic = active && enabled && sharing
    if !automatic { exception = false }
    if !active { manual = false }
  }

  mutating func pause() { manual = active }
  mutating func reveal() {
    manual = false
    exception = automatic
  }
}

// A separate key window keeps touch and hardware keyboard events out of
// the remote canvas. Only the scene that owns this session is covered.
final class RuangScreenShield: NSObject {
  private weak var source: UIWindow?
  private weak var previousKey: UIWindow?
  private var panel: UIWindow?
  private var policy = CapturePolicy()
  private let caption = UILabel()
  private let uncover = UIButton(type: .system)

  func install(in window: UIWindow?) {
    guard let window = window,
          let host = window.rootViewController as? RuangFlutterViewController else { return }
    source = window
    host.ruang.updateShield = { [weak self] pause in
      self?.refresh(pause: pause)
    }
    NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
      name: UIScreen.capturedDidChangeNotification, object: nil)
    refresh()
  }

  @objc private func screenChanged() { refresh() }

  @objc private func reveal() {
    policy.reveal()
    refresh()
  }

  func refresh(pause: Bool = false) {
    guard let source = source, let scene = source.windowScene,
          let host = source.rootViewController as? RuangFlutterViewController else { return }
    let bridge = host.ruang
    let captured = scene.screen.isCaptured
    policy.update(active: bridge.remoteCanvas, enabled: bridge.protectSharing, sharing: captured)
    if pause { policy.pause() }
    guard policy.covered else {
      guard let current = panel else { return }
      let restoreKey = current.isKeyWindow
      current.isHidden = true
      panel = nil
      if restoreKey && scene.activationState == .foregroundActive {
        if let previous = previousKey, !previous.isHidden {
          previous.makeKey()
        } else if !source.isHidden {
          source.makeKey()
        }
      }
      bridge.shieldChanged?(false)
      return
    }
    let id = Locale.preferredLanguages.first?.hasPrefix("id") == true
    caption.text = captured
      ? (id ? "Layar iPad sedang dibagikan atau direkam." : "This iPad is sharing or recording its screen.")
      : (id ? "Tampilan iPad ditutup. Sesi PC masih aktif." : "iPad view covered. Your PC session is still connected.")
    let action = captured
      ? (id ? "Tampilkan saat berbagi" : "Show while sharing")
      : (id ? "Kembali ke sesi" : "Return to session")
    if panel != nil {
      uncover.configuration?.title = action
      return
    }
    let overlay = UIWindow(windowScene: scene)
    let root = UIViewController()
    overlay.rootViewController = root
    overlay.windowLevel = .alert + 1
    let view = root.view!
    view.backgroundColor = UIColor(red: 0.035, green: 0.12, blue: 0.14, alpha: 1)
    view.accessibilityViewIsModal = true
    let title = UILabel()
    title.text = "Ruang"
    title.textColor = .white
    title.font = .preferredFont(forTextStyle: .largeTitle)
    title.adjustsFontForContentSizeCategory = true
    title.textAlignment = .center
    caption.textAlignment = .center
    caption.font = .preferredFont(forTextStyle: .body)
    caption.adjustsFontForContentSizeCategory = true
    caption.textColor = .white
    caption.numberOfLines = 0
    var config = UIButton.Configuration.filled()
    config.title = action
    uncover.configuration = config
    uncover.tintColor = UIColor(red: 0.02, green: 0.47, blue: 0.42, alpha: 1)
    uncover.removeTarget(self, action: #selector(reveal), for: .touchUpInside)
    uncover.addTarget(self, action: #selector(reveal), for: .touchUpInside)
    let group = UIStackView(arrangedSubviews: [title, caption, uncover])
    group.axis = .vertical
    group.spacing = 16
    group.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(group)
    NSLayoutConstraint.activate([
      group.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      group.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      group.widthAnchor.constraint(lessThanOrEqualToConstant: 340),
      group.widthAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.widthAnchor, constant: -32),
      uncover.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
    ])
    previousKey = scene.windows.first(where: { $0.isKeyWindow })
    source.endEditing(true)
    panel = overlay
    overlay.makeKeyAndVisible()
    bridge.shieldChanged?(true)
    UIAccessibility.post(notification: .screenChanged, argument: uncover)
  }

  func disconnect() {
    NotificationCenter.default.removeObserver(self)
    panel?.isHidden = true
    panel = nil
    source = nil
  }
}
