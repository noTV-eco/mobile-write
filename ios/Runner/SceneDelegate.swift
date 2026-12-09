import Flutter
import UIKit

/// Apple Pencil double-tap and squeeze (Pencil Pro, iOS 17.5+) are sent to Dart
/// on the `dev.noemt.write/pen_events` event channel as `{type: 'doubleTap'}`
/// and `{type: 'squeeze'}`. The Dart side maps them to the user's chosen action.
/// NOTE: written without an Xcode toolchain; not compiled on the build server.
class SceneDelegate: FlutterSceneDelegate, UIPencilInteractionDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    DispatchQueue.main.async { [weak self] in self?.attachPencilInteraction() }
  }

  private func attachPencilInteraction() {
    guard let view = window?.rootViewController?.view else { return }
    if view.interactions.contains(where: { $0 is UIPencilInteraction }) { return }
    let interaction = UIPencilInteraction()
    interaction.delegate = self
    view.addInteraction(interaction)
  }

  // iOS 12.1 - 17.4
  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    PenEvents.shared.send("doubleTap")
  }

  @available(iOS 17.5, *)
  func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
    PenEvents.shared.send("doubleTap")
  }

  @available(iOS 17.5, *)
  func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
    if squeeze.phase == .ended { PenEvents.shared.send("squeeze") }
  }
}

/// Event channel stream shared by the scene delegate.
final class PenEvents: NSObject, FlutterStreamHandler {
  static let shared = PenEvents()
  private var sink: FlutterEventSink?

  func register(with messenger: FlutterBinaryMessenger) {
    FlutterEventChannel(name: "dev.noemt.write/pen_events", binaryMessenger: messenger).setStreamHandler(self)
  }

  func send(_ type: String) {
    sink?(["type": type])
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
}
