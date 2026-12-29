import Flutter
import UIKit

/// State belongs to the connected scene. No shared defaults or text payloads.
final class RuangNativeBridge {
  private(set) var remoteCanvas = false
  private(set) var localComposer = false
  private(set) var coverPreviews = true
  private(set) var protectSharing = false
  var updateShield: ((Bool) -> Void)?
  var shieldChanged: ((Bool) -> Void)?
  var shouldCover: Bool { remoteCanvas && coverPreviews }

  func accept(_ call: FlutterMethodCall, result: FlutterResult) -> Bool {
    guard let value = call.arguments as? Bool else { return false }
    switch call.method {
    case "localComposer":
      localComposer = value
    case "sessionActive":
      remoteCanvas = value
      if !value { localComposer = false }
    case "protectSharing":
      protectSharing = value
    case "coverNow":
      guard remoteCanvas, updateShield != nil else { result(false); return true }
    case "privacyCurtain":
      coverPreviews = value
    default:
      return false
    }
    updateShield?(call.method == "coverNow" && value)
    result(true)
    return true
  }
}
