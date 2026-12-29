import UIKit
import Flutter
import AVFoundation
import GameController

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    do {
      // Mix remote audio with other apps while still respecting silent mode.
      try AVAudioSession.sharedInstance().setCategory(.ambient)
    } catch {
      NSLog("Failed to configure audio mixing: %@", error.localizedDescription)
    }
    dummyMethodToEnforceBundling();
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // With the UIScene life cycle, the FlutterViewController only exists once the scene
  // connects, and FlutterAppDelegate reaches its engine through `window`. A launch URL
  // also arrives with the scene instead of in launchOptions, so forward it to plugins here.
  func sceneWillConnect(window: UIWindow?, launchURL: URL?) {
    self.window = window
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      registerRuang(on: controller)
    }
    var launchOptions: [UIApplication.LaunchOptionsKey: Any] = [:]
    if let launchURL = launchURL {
      launchOptions[.url] = launchURL
    }
    _ = super.application(UIApplication.shared, didFinishLaunchingWithOptions: launchOptions)
  }
    
  private func registerRuang(on controller: FlutterViewController) {
    let channel = FlutterMethodChannel(name: "ruang/ipad", binaryMessenger: controller.binaryMessenger)
    if let host = controller as? RuangFlutterViewController {
      host.ruang.shieldChanged = { covered in
        channel.invokeMethod("shieldChanged", arguments: covered)
      }
    }
    channel.setMethodCallHandler { [weak controller] call, result in
      if let host = controller as? RuangFlutterViewController,
         host.ruang.accept(call, result: result) { return }
      if call.method == "hardwareKeyboard" {
        result(GCKeyboard.coalesced != nil)
        return
      }
      if call.method == "readClipboardPng" {
        guard controller?.viewIfLoaded?.window?.windowScene?.activationState == .foregroundActive else {
          result(FlutterError(code: "clipboard_unavailable", message: nil, details: nil))
          return
        }
        RuangClipboard.readPng(result)
        return
      }
      guard call.method == "sharePng" || call.method == "copyPng" || call.method == "copyLocalText" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let host = controller, host.viewIfLoaded?.window?.windowScene?.activationState == .foregroundActive,
            let bytes = call.arguments as? FlutterStandardTypedData,
            !bytes.data.isEmpty, bytes.data.count <= 32 * 1024 * 1024 else {
        result(false)
        return
      }
      if call.method == "copyLocalText" {
        result(RuangClipboard.copyLocalText(bytes.data))
        return
      }
      if call.method == "copyPng" {
        UIPasteboard.general.setItems([["public.png": bytes.data]], options: [.localOnly: true])
        result(true)
        return
      }
      guard host.presentedViewController == nil else {
        result(false)
        return
      }
      let item = NSItemProvider()
      item.suggestedName = "Ruang.png"
      let png = bytes.data
      item.registerDataRepresentation(forTypeIdentifier: "public.png", visibility: .all) { complete in
        complete(png, nil)
        return nil
      }
      let config = UIActivityItemsConfiguration(itemProviders: [item])
      let share = UIActivityViewController(activityItemsConfiguration: config)
      share.excludedActivityTypes = [.saveToCameraRoll]
      share.popoverPresentationController?.sourceView = host.view
      share.popoverPresentationController?.sourceRect = CGRect(
        x: host.view.bounds.midX, y: host.view.bounds.maxY - host.view.safeAreaInsets.bottom - 40,
        width: 1, height: 1)
      share.completionWithItemsHandler = { _, completed, _, error in result(completed && error == nil) }
      host.present(share, animated: true)
    }
  }

  public func dummyMethodToEnforceBundling() {
      dummy_method_to_enforce_bundling();
    session_get_rgba(nil, 0);
  }
}
