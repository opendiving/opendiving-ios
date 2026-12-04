import Observation
import SwiftUI

/// Where the QR button's growth into the connect link's pane stands: 0 the button, 1 the pane. A
/// tap on the button opens it, and closing it folds it back; nothing drags it.
///
/// The page's top bar trades its buttons for the pane's once the pane has grown, and trades them
/// back before it folds: an item joining or leaving the bar lays the page out anew, which cuts
/// short a growth or a fold under way.
@MainActor
@Observable
final class ConnectLinkMorph {
  /// Whether the pane is drawn over the page, from the tap to the end of closing.
  private(set) var isPresented = false
  private(set) var progress: CGFloat = 0
  /// Whether the pane stands open with its controls in the page's bars, from the end of its growth
  /// to the start of its closing.
  private(set) var isOpen = false
  /// Whether the pane has drawn its copy of the button where the button is, so the button can step
  /// aside and the progress can move.
  var coversButton = false {
    didSet {
      guard coversButton, !oldValue, let end = waitingEnd else { return }
      settle(at: end)
    }
  }
  var animation: Animation = .spring(duration: 0.45, bounce: 0.15)
  /// Where the progress settles once the pane can show it moving there.
  private var waitingEnd: CGFloat?
  private var isClosing = false

  /// How long the bar takes to trade its buttons back, before the pane folds.
  private static let barTrade = Duration.milliseconds(300)

  func open() {
    guard !isPresented else { return }
    progress = 0
    Self.withoutAnimation { isPresented = true }
    settle(at: 1)
  }

  func close() {
    guard isPresented, !isClosing else { return }
    isClosing = true
    guard isOpen else { return settle(at: 0) }
    withAnimation { isOpen = false }
    Task {
      try? await Task.sleep(for: Self.barTrade)
      settle(at: 0)
    }
  }

  private func settle(at end: CGFloat) {
    guard coversButton else {
      waitingEnd = end
      return
    }
    waitingEnd = nil
    withAnimation(animation) {
      progress = end
    } completion: { [weak self] in
      guard let self, progress == end else { return }
      if end == 1 {
        guard !isClosing else { return }
        withAnimation { isOpen = true }
      } else {
        coversButton = false
        isClosing = false
        Self.withoutAnimation { isPresented = false }
      }
    }
  }

  /// Shows or takes away the pane without a transition of its own: its scene animates what moves.
  private static func withoutAnimation(_ change: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, change)
  }
}
