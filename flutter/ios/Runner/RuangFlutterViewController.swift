import Flutter
import UIKit

@objc(RuangFlutterViewController)
final class RuangFlutterViewController: FlutterViewController {
  let ruang = RuangNativeBridge()

  override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
    if ruang.remoteCanvas && !ruang.localComposer { return .none }
    return .default
  }
}
