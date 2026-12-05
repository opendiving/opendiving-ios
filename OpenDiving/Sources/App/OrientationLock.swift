import UIKit

/// The orientations the app turns to: portrait, but while a screen that is drawn across the
/// phone — the full-screen profile — asks for landscape. The project lists landscape so that
/// this can allow it; the app delegate answers iOS with ``mask``.
enum OrientationLock {
  private(set) static var mask: UIInterfaceOrientationMask = .portrait

  /// Allows `mask` and turns the screen to it, whichever way the phone is held.
  static func set(_ mask: UIInterfaceOrientationMask) {
    guard mask != self.mask else { return }
    self.mask = mask
    guard
      let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
    else { return }
    var controller = scene.keyWindow?.rootViewController
    while let current = controller {
      current.setNeedsUpdateOfSupportedInterfaceOrientations()
      controller = current.presentedViewController
    }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
  }
}
