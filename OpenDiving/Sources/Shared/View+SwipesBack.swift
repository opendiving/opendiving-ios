import SwiftUI
import UIKit

extension View {
  /// Lets a page that hides the system back button for one of its own still be swiped back from
  /// the screen's edge, which hiding the button turns off; not while `isEnabled` is false, as
  /// while something is drawn over the page.
  func swipesBackWithoutBackButton(isEnabled: Bool = true) -> some View {
    background(SwipeBack(isEnabled: isEnabled))
  }
}

/// Answers the navigation controller's edge swipe while the page is on top, and hands it back to
/// the system's own answer before anything is pushed over the page or the page leaves.
private struct SwipeBack: UIViewControllerRepresentable {
  let isEnabled: Bool

  func makeUIViewController(context: Context) -> Controller { Controller() }
  func updateUIViewController(_ controller: Controller, context: Context) {
    controller.isEnabled = isEnabled
  }

  final class Controller: UIViewController, UIGestureRecognizerDelegate {
    var isEnabled = true
    private weak var systemDelegate: (any UIGestureRecognizerDelegate)?

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      guard let pop = navigationController?.interactivePopGestureRecognizer, pop.delegate !== self
      else { return }
      systemDelegate = pop.delegate
      pop.delegate = self
    }

    override func viewWillDisappear(_ animated: Bool) {
      super.viewWillDisappear(animated)
      guard let pop = navigationController?.interactivePopGestureRecognizer, pop.delegate === self
      else { return }
      pop.delegate = systemDelegate
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
      isEnabled && (navigationController?.viewControllers.count ?? 0) > 1
    }
  }
}
