import UIKit

/// The orientations the app turns to: portrait, but while a screen that is drawn across the
/// phone — the full-screen profile — allows landscape too. The project lists landscape so that
/// this can allow it; the app delegate answers iOS with ``mask``.
enum OrientationLock {
  private(set) static var mask: UIInterfaceOrientationMask = .portrait

  /// Allows `mask` and turns the screen to it, whichever way the phone is held.
  static func set(_ mask: UIInterfaceOrientationMask) {
    guard allow(mask), let scene else { return }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
  }

  /// Allows `mask`, the screen turning only where the phone is held in one it allows and the
  /// screen is not. False where `mask` was already allowed.
  @discardableResult
  static func allow(_ mask: UIInterfaceOrientationMask) -> Bool {
    guard mask != self.mask else { return false }
    self.mask = mask
    var controller = scene?.keyWindow?.rootViewController
    while let current = controller {
      current.setNeedsUpdateOfSupportedInterfaceOrientations()
      controller = current.presentedViewController
    }
    return true
  }

  private static var scene: UIWindowScene? {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
  }
}
