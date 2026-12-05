import Observation
import SwiftUI

/// Where the QR button's growth into the connect link's pane stands: 0 the button, 1 the pane. A
/// tap on the button opens it, and closing it folds it back; nothing drags it. The page's bars trade
/// their buttons for the pane's as it starts to grow, and back as it starts to fold.
///
/// The progress is worked out from the clock at each frame, along a spring, rather than left to a
/// SwiftUI animation: an item joining or leaving a bar lays the page out anew, which cuts an
/// animation under way short, and the bars change in the middle of every move.
@MainActor
@Observable
final class ConnectLinkMorph {
  /// Whether the pane is drawn over the page, from the tap to the end of closing.
  private(set) var isPresented = false
  /// Whether the pane is open or opening, its controls in the page's bars.
  private(set) var isOpen = false
  /// Where the button that opens the pane is drawn, in the window's space, as the button reports
  /// it: unobserved, so its moves redraw nothing.
  @ObservationIgnored var buttonFrame = CGRect.zero
  /// Where the button was as the pane opened, which it grows from and folds back into. Kept rather
  /// than followed: the button moves along the bar as the bars trade their buttons, and followed
  /// there, the fold landed at the bar's far end on iOS 26.
  private(set) var openedFrom = CGRect.zero
  /// Whether the pane has drawn its copy of the button where the button is, so the button can step
  /// aside and the progress can move.
  var coversButton = false {
    didSet {
      guard coversButton, !oldValue else { return }
      move(to: target)
    }
  }
  /// A short ease in place of the spring, for Reduce Motion.
  var reducesMotion = false
  /// The move under way; nil at rest.
  private(set) var motion: Motion?
  private var resting: CGFloat = 0
  /// Where the progress is headed, under way or once the pane can show it moving.
  private var target: CGFloat = 0
  /// Counts moves, so one cut short by the next does not settle where it was going.
  private var moves = 0

  struct Motion {
    let from: CGFloat
    let to: CGFloat
    /// The progress's speed as the move starts, carried over from one it cuts short.
    let velocity: CGFloat
    let start: Date
  }

  private static let spring = Spring(duration: 0.45, bounce: 0.15)
  private static let ease: TimeInterval = 0.2

  /// The progress at `date`; never short of the button, which the spring's bounce on the way back
  /// would otherwise shrink the glass below just before the button stands in for it again.
  func progress(at date: Date) -> CGFloat {
    guard let motion else { return resting }
    let time = date.timeIntervalSince(motion.start)
    let span = motion.to - motion.from
    let value: CGFloat
    if reducesMotion {
      let share = min(max(time / Self.ease, 0), 1)
      value = motion.from + span * share * share * (3 - 2 * share)
    } else {
      value =
        motion.from
        + Self.spring.value(target: span, initialVelocity: motion.velocity, time: max(time, 0))
    }
    return max(value, 0)
  }

  func open() {
    guard !isPresented else { return }
    // The pane draws what moves.
    withoutAnimation {
      openedFrom = buttonFrame
      isPresented = true
    }
    move(to: 1)
  }

  func close() {
    guard isPresented, target != 0 else { return }
    move(to: 0)
  }

  private func move(to end: CGFloat) {
    target = end
    guard coversButton else { return }
    let now = Date.now
    motion = Motion(from: progress(at: now), to: end, velocity: velocity(at: now), start: now)
    withAnimation { isOpen = end == 1 }
    moves += 1
    let move = moves
    let duration = reducesMotion ? Self.ease : Self.spring.settlingDuration
    Task {
      try? await Task.sleep(for: .seconds(duration))
      guard move == moves else { return }
      motion = nil
      resting = end
      if end == 0 {
        coversButton = false
        withoutAnimation { isPresented = false }
      }
    }
  }

  private func velocity(at date: Date) -> CGFloat {
    guard let motion, !reducesMotion else { return 0 }
    return Self.spring.velocity(
      target: motion.to - motion.from, initialVelocity: motion.velocity,
      time: date.timeIntervalSince(motion.start))
  }
}
