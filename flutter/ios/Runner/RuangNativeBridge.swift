import Flutter
import UIKit

/// State belongs to the connected scene. No shared defaults or text payloads.
final class RuangNativeBridge {
  private(set) var remoteCanvas = false
  private(set) var localComposer = false
  private(set) var coverPreviews = true
  var shouldCover: Bool { remoteCanvas && coverPreviews }

  func accept(_ call: FlutterMethodCall, result: FlutterResult) -> Bool {
    guard let value = call.arguments as? Bool else { return false }
    switch call.method {
    case "localComposer":
      localComposer = value
    case "sessionActive":
      remoteCanvas = value
      if !value { localComposer = false }
    case "privacyCurtain":
      coverPreviews = value
    default:
      return false
    }
    result(true)
    return true
  }
}
