import Observation
import OpenDivingKit
import SwiftUI

/// Where the QR button's growth into the connect link's pane stands: 0 the button, 1 the pane. A
/// tap on the button opens it, and closing it folds it back. The page's bars trade their buttons
/// for the pane's as it starts to grow, and back as it starts to fold. The open pane can be held
/// and carried, as ``PaneHold`` has it: let go, it folds back into the button from where it is, or
/// settles back where it opened.
///
/// The progress, and the pane's way back, are worked out from the clock at each frame, along a
/// spring, rather than left to a SwiftUI animation: an item joining or leaving a bar lays the page
/// out anew, which cuts an animation under way short, and the bars change in the middle of every
/// move; and a finger taking the pane up again on its way back takes it from where it is drawn.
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
  /// The pane as a finger last left it: held, let go to fold, or let go to settle back, which
  /// ``settling`` then moves it along. Nil where it stands as it opened.
  private var hold: PaneHold?
  /// The pane's way back to where it opened; nil but while it settles.
  private var settling: Settling?
  /// How far the pane was carried as the finger holding it came down, since it was taken up on its
  /// way back; nil while no finger holds it.
  @ObservationIgnored private var heldFrom: SIMD2<Double>?
  /// When the finger holding the pane last moved it.
  @ObservationIgnored private var movedAt = Date.now
  /// Counts the pane's ways back, so one cut short by a finger does not end where it was going.
  @ObservationIgnored private var settles = 0
  private var resting: CGFloat = 0
  /// Where the progress is headed, under way or once the pane can show it moving.
  private var target: CGFloat = 0
  /// Counts moves, so one cut short by the next does not settle where it was going.
  private var moves = 0

  struct Motion {
    let from: CGFloat
    let to: CGFloat
    /// The progress's speed as the move starts: a flick's, or carried over from a move it cuts
    /// short.
    let velocity: CGFloat
    let start: Date
  }

  struct Settling {
    let from: SIMD2<Double>
    /// The finger's speed as it let go, in points a second.
    let velocity: SIMD2<Double>
    let start: Date
  }

  /// Whether anything moves along the clock.
  var isMoving: Bool { motion != nil || settling != nil }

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

  /// The pane as it is drawn at `date`, held or on its way back; nil where it stands as it opened.
  func hold(at date: Date) -> PaneHold? {
    guard var hold else { return nil }
    if let settling {
      let time = max(date.timeIntervalSince(settling.start), 0)
      if reducesMotion {
        let share = min(time / Self.ease, 1)
        hold.translation = settling.from * (1 - share * share * (3 - 2 * share))
      } else {
        hold.translation =
          settling.from
          + SIMD2(
            Self.spring.value(
              target: -settling.from.x, initialVelocity: settling.velocity.x, time: time),
            Self.spring.value(
              target: -settling.from.y, initialVelocity: settling.velocity.y, time: time))
      }
    }
    return hold
  }

  /// The open pane carried by a finger that came down on it at `start` and has moved `translation`
  /// since, at `time`, in the scene's space, which is `height` tall. Taken up on its way back, it is
  /// carried on from where it is drawn.
  func carry(from start: CGPoint, by translation: CGSize, height: CGFloat, at time: Date) {
    guard isOpen else { return }
    let moved = SIMD2(Double(translation.width), Double(translation.height))
    if heldFrom == nil {
      let drawn = hold(at: .now)
      heldFrom = drawn?.translation ?? .zero
      hold = PaneHold(
        start: drawn?.start ?? SIMD2(Double(start.x), Double(start.y)), translation: .zero,
        height: Double(height))
      settles += 1
      settling = nil
      movedAt = time
    }
    let carried = (heldFrom ?? .zero) + moved
    if carried != hold?.translation { movedAt = time }
    hold?.translation = carried
  }

  /// Lets the pane go at `time`, the gesture measuring the finger's speed as `velocity`: near the
  /// top or the foot, or flicked toward either, it folds back into the button from where it is,
  /// carried on toward it as fast as it was moving that way, and anywhere else it settles back
  /// where it opened. `pane` is where it stands open and `button` where it folds into, both in the
  /// scene's space. Whether it folds, which closes the pane.
  func letGo(velocity: CGSize, at time: Date, pane: CGRect, button: CGRect) -> Bool {
    guard heldFrom != nil, let hold else { return false }
    heldFrom = nil
    // Closing under it, the pane is on its way to the button already.
    guard isOpen else { return false }
    let speed = PaneHold.letGoVelocity(
      SIMD2(Double(velocity.width), Double(velocity.height)),
      resting: time.timeIntervalSince(movedAt))
    if hold.folds(velocity: speed) {
      let approach = hold.approach(
        velocity: speed, centre: SIMD2(Double(pane.midX), Double(pane.midY)),
        target: SIMD2(Double(button.midX), Double(button.midY)))
      move(to: 0, velocity: -approach)
      return true
    }
    settle(from: hold, velocity: speed)
    return false
  }

  /// Settles the pane back from a finger that left it without letting go, as a gesture cancelled.
  func drop() {
    guard heldFrom != nil, let hold else { return }
    heldFrom = nil
    guard isOpen else { return }
    settle(from: hold, velocity: .zero)
  }

  private func settle(from hold: PaneHold, velocity: SIMD2<Double>) {
    settling = Settling(from: hold.translation, velocity: velocity, start: .now)
    settles += 1
    let settle = settles
    let duration = reducesMotion ? Self.ease : Self.spring.settlingDuration
    Task {
      try? await Task.sleep(for: .seconds(duration))
      guard settle == settles else { return }
      settling = nil
      self.hold = nil
    }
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

  /// Moves the progress to `end`, starting at `velocity` where given and otherwise as fast as the
  /// move it cuts short.
  private func move(to end: CGFloat, velocity start: CGFloat? = nil) {
    target = end
    guard coversButton else { return }
    let now = Date.now
    motion = Motion(
      from: progress(at: now), to: end, velocity: start ?? velocity(at: now), start: now)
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
        hold = nil
        heldFrom = nil
        settles += 1
        settling = nil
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
