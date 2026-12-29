import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  private let privacyCurtain = PrivacyCurtain()
  private let shield = RuangScreenShield()

  func sceneDidDisconnect(_ scene: UIScene) {
    shield.disconnect()
  }

  func sceneWillResignActive(_ scene: UIScene) {
    privacyCurtain.show(in: window)
  }

  func sceneDidEnterBackground(_ scene: UIScene) {
    privacyCurtain.show(in: window)
  }

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    (UIApplication.shared.delegate as? AppDelegate)?.sceneWillConnect(
      window: window, launchURL: connectionOptions.urlContexts.first?.url)
    shield.install(in: window)
    if #available(iOS 17.0, *) {
      window?.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
        (window: UIWindow, _: UITraitCollection) in
        Self.refreshKeyboard(in: window)
      }
    }
  }

  func sceneDidBecomeActive(_ scene: UIScene) {
    shield.refresh()
    privacyCurtain.hide()
    Self.refreshKeyboard(in: window)
  }

  func windowScene(
    _ windowScene: UIWindowScene,
    didUpdate previousCoordinateSpace: UICoordinateSpace,
    interfaceOrientation previousInterfaceOrientation: UIInterfaceOrientation,
    traitCollection previousTraitCollection: UITraitCollection
  ) {
    if #available(iOS 17.0, *) { return }
    if previousTraitCollection.userInterfaceStyle != windowScene.traitCollection.userInterfaceStyle {
      Self.refreshKeyboard(in: window)
    }
  }

  private static func refreshKeyboard(in window: UIWindow?) {
    guard let window = window, let host = window.rootViewController?.viewIfLoaded else { return }
    let style = window.traitCollection.userInterfaceStyle
    guard style != .unspecified else { return }
    _ = RuangRefreshKeyboard(host, style == .dark ? .dark : .light)
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }
    for context in URLContexts {
      _ = appDelegate.application(UIApplication.shared, open: context.url, options: [:])
    }
  }
}
