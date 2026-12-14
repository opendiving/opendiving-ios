import Foundation

/// A field of the app's icons, one to each cell of a grid in a random kind, size and small offset,
/// lit by slow caustics, rippling out from a touch and leaving a wake behind a drag; a ripple's
/// crest sets the icons it passes taking a step of their motion. Each frame gives every lit cell
/// its brightness, the frame of its step and how far the ripple pushes it; the rest stand dim and
/// still.
public final class IconWaves {
  public enum Kind: Int, CaseIterable, Sendable {
    /// The logo's bubbles, which climb a slot in a step.
    case mark
    /// The Commons' bubbles, which cross once and gather again.
    case commons
    /// The dive-site pin, which hops.
    case site
    /// The suitcase, which rocks on its wheels.
    case trip
    /// The fish, which darts forward and back, wagging.
    case fish
    /// The twinset and the single tank, which bob as they breathe out.
    case twinset, tank
  }

  public struct Cell: Equatable, Sendable {
    public let kind: Kind
    /// Facing left: only a fish, which swims either way.
    public let isMirrored: Bool
    /// The icon's side, as a share of ``markSide``.
    public let scale: Double
    /// Where its centre sits off the cell's.
    public let offset: SIMD2<Double>
  }

  /// Every cell's side, in points.
  public static let cellSide = 18.0
  /// The largest icon's side, in points: its 24-unit box. Cells scale down from it.
  public static let markSide = 15.0
  /// The brightness steps a frame rounds a cell to: 0 at rest, the last at a crest.
  public static let levelCount = 24
  /// The frames a step of an icon's motion is drawn in: 0 at rest.
  public static let frameCount = 12

  private static let minSide = 8.0
  /// Identical diagonal marks on a strict lattice line up into stripes.
  private static let jitter = 3.0
  private static let mix: [Kind: Double] = [
    .mark: 0.32, .commons: 0.1, .site: 0.12, .trip: 0.1, .fish: 0.16, .twinset: 0.1, .tank: 0.1,
  ]
  private static let stepDuration = 0.65
  /// Idle steps per cell per second.
  private static let ambientSteps = 4e-4
  /// The ripple front's speed, in points a second.
  private static let speed = 540.0
  /// The softness of the leading edge, and how far the trailing rings persist behind it.
  private static let lead = 22.0
  private static let tail = 130.0
  private static let ringNumber = 2 * Double.pi / 72
  /// How far a crest shoves the icons outward.
  private static let push = 3.0
  /// The brightness ceiling of the idle caustics.
  private static let ambient = 0.09
  private static let maxRipples = 48
  /// How far a drag goes between the ripples of its wake.
  private static let wakeSpacing = 120.0

  public let columns: Int
  public let rows: Int
  public let cells: [Cell]

  /// The cells lit in the last frame.
  public private(set) var lit: [Int] = []
  /// Each cell's brightness in the last frame, below ``levelCount``; read for a lit cell.
  public private(set) var levels: [UInt8]
  /// Each cell's frame of its step in the last frame, below ``frameCount``; read for a lit cell.
  public private(set) var frames: [UInt8]
  /// How far a ripple pushes each cell in the last frame; read for a lit cell.
  public private(set) var shifts: [SIMD2<Double>]

  struct Ripple {
    let centre: SIMD2<Double>
    let start: TimeInterval
    let strength: Double
    let speed: Double
    /// Seconds to fade by e.
    let life: Double
    /// A glow where it started, under Reduce Motion, rather than a ring that travels.
    let isCalm: Bool
  }

  private(set) var ripples: [Ripple] = []
  private var dragAnchor: SIMD2<Double>?
  private var random: SplitMix64
  /// The first frame's time, which the caustics count from.
  private var origin: TimeInterval?
  private var last: TimeInterval?
  private var brightness: [Double]
  /// The afterglow a ripple leaves.
  private var glow: [Double]
  /// How far into its step each cell is, and where the step ends; equal at rest.
  private var phase: [Double]
  private var target: [Double]
  private var columnWarp: [(Double, Double)]
  private var rowWarp: [(Double, Double)]

  public init(width: Double, height: Double, seed: UInt64 = .random(in: .min ... .max)) {
    var random = SplitMix64(seed: seed)
    columns = max(0, Int((width / Self.cellSide).rounded(.up)))
    rows = max(0, Int((height / Self.cellSide).rounded(.up)))
    let count = columns * rows
    cells = (0..<count).map { _ in Self.cell(using: &random) }
    self.random = random
    levels = Array(repeating: 0, count: count)
    frames = Array(repeating: 0, count: count)
    shifts = Array(repeating: .zero, count: count)
    brightness = Array(repeating: 0, count: count)
    glow = Array(repeating: 0, count: count)
    phase = Array(repeating: 0, count: count)
    target = Array(repeating: 0, count: count)
    columnWarp = Array(repeating: (0, 0), count: columns)
    rowWarp = Array(repeating: (0, 0), count: rows)
    lit.reserveCapacity(count)
  }

  /// Where cell `index`'s icon is centred at rest.
  public func centre(of index: Int) -> SIMD2<Double> {
    SIMD2(
      Double(index % columns) * Self.cellSide + Self.cellSide / 2,
      Double(index / columns) * Self.cellSide + Self.cellSide / 2) + cells[index].offset
  }

  /// Whether a ripple is still spreading or glowing.
  public var isRippling: Bool { !ripples.isEmpty }

  /// A ripple out from where a touch lands, and the start of a drag.
  public func touch(at point: SIMD2<Double>, time: TimeInterval, calm: Bool) {
    dragAnchor = point
    spawn(at: point, time: time, strength: 1, speed: Self.speed, life: 1.5, calm: calm)
  }

  /// A smaller ripple each time the drag has gone a wake's spacing.
  public func drag(to point: SIMD2<Double>, time: TimeInterval, calm: Bool) {
    guard let anchor = dragAnchor, Self.length(point - anchor) > Self.wakeSpacing else { return }
    dragAnchor = point
    spawn(at: point, time: time, strength: 0.42, speed: Self.speed * 0.55, life: 0.6, calm: calm)
  }

  public func endDrag() {
    dragAnchor = nil
  }

  /// Works out the frame at `time`: still caustics and no steps when `calm`.
  public func advance(to time: TimeInterval, calm: Bool) {
    let elapsed = time - (origin ?? time)
    if origin == nil { origin = time }
    let dt = min(0.05, max(0, time - (last ?? time)))
    last = time

    for i in brightness.indices {
      brightness[i] = 0
      shifts[i] = .zero
    }
    for k in ripples.indices.reversed() where !apply(ripples[k], at: time, dt: dt) {
      ripples.remove(at: k)
    }

    // Idle caustics: isolines of two domain-warped sines, brighter toward the surface. Each inner
    // warp depends on one axis, so it is worked out once a column or a row.
    let t = calm ? 0 : elapsed
    for column in 0..<columns {
      let u = Double(column) * Self.cellSide / 170
      columnWarp[column] = (u * 2.1 + t * 0.21, sin(u * 1.9 - t * 0.3) * 1.2)
    }
    for row in 0..<rows {
      let w = Double(row) * Self.cellSide / 170
      rowWarp[row] = (sin(w * 1.7 + t * 0.35) * 1.3, w * 2.3 - t * 0.17)
    }

    let fade = exp(-dt / 0.42)
    let step = dt / Self.stepDuration
    let top = Double(Self.levelCount - 1)
    lit.removeAll(keepingCapacity: true)
    var i = 0
    for row in 0..<rows {
      let surface = Self.ambient * (0.45 + 0.55 * (1 - Double(row) / Double(rows)))
      let (ra, rb) = rowWarp[row]
      for column in 0..<columns {
        let (ca, cb) = columnWarp[column]
        let p = sin(ca + ra) + sin(rb + cb)
        let line = max(0, 1 - abs(p) * 1.15)
        let v = brightness[i]
        glow[i] = max(glow[i] * fade, v * 0.5)
        // A soft knee: overlapping ripples brighten toward the crest without flooding it.
        var x = max(v, glow[i]) + line * line * surface
        if x > 0.7 { x = 0.7 + 0.3 * (1 - exp((0.7 - x) / 0.3)) }
        let cellLevel = UInt8(min(top, max(0, (x * top).rounded())))
        var cellFrame: UInt8 = 0
        if target[i] > phase[i] {
          phase[i] = min(target[i], phase[i] + step)
          if phase[i] == target[i] {
            phase[i] = 0
            target[i] = 0
          } else {
            let share = Self.ease(phase[i]) * Double(Self.frameCount)
            cellFrame = UInt8(Int(share.rounded()) % Self.frameCount)
          }
        }
        levels[i] = cellLevel
        frames[i] = cellFrame
        if cellLevel > 0 || cellFrame > 0 { lit.append(i) }
        i += 1
      }
    }

    // A stray step now and then keeps the resting field alive.
    if !calm, !cells.isEmpty,
      Double.random(in: 0..<1, using: &random) < Double(cells.count) * dt * Self.ambientSteps
    {
      takeStep(Int.random(in: 0..<cells.count, using: &random))
    }
  }

  private static func cell(using random: inout SplitMix64) -> Cell {
    var r = Double.random(in: 0..<1, using: &random)
    var kind = Kind.allCases.last!
    for candidate in Kind.allCases {
      let share = mix[candidate] ?? 0
      if r < share {
        kind = candidate
        break
      }
      r -= share
    }
    // Mixed sizes, like letters of one font: the smaller the more common, and each kept inside its
    // cell, so the small ones have room to wander further off the grid.
    let side = minSide + (markSide - minSide) * pow(Double.random(in: 0..<1, using: &random), 1.3)
    let room = min(jitter, max(0, (cellSide - side) / 2 - 0.5))
    let offset = SIMD2(
      Double.random(in: -1...1, using: &random) * room,
      Double.random(in: -1...1, using: &random) * room)
    let isMirrored = kind == .fish && Bool.random(using: &random)
    return Cell(kind: kind, isMirrored: isMirrored, scale: side / markSide, offset: offset)
  }

  private func spawn(
    at centre: SIMD2<Double>, time: TimeInterval, strength: Double, speed: Double, life: Double,
    calm: Bool
  ) {
    ripples.append(
      Ripple(
        centre: centre, start: time, strength: strength, speed: speed, life: life, isCalm: calm))
    if ripples.count > Self.maxRipples { ripples.removeFirst() }
  }

  /// Starts a step of cell `i`'s motion, unless it is in one.
  private func takeStep(_ i: Int) {
    if target[i] == phase[i] { target[i] = phase[i] + 1 }
  }

  /// Adds `ripple` to the frame at `time`: a bright leading edge with a few dimmer rings trailing
  /// it, fading. False once it has faded away.
  private func apply(_ ripple: Ripple, at time: TimeInterval, dt: Double) -> Bool {
    let age = max(0, time - ripple.start)
    if ripple.isCalm {
      let amplitude = ripple.strength * exp(-age / 0.45)
      guard amplitude >= 0.02 else { return false }
      splat(at: ripple.centre, radius: 140, strength: amplitude * 0.8)
      return true
    }
    let radius = ripple.speed * age
    let amplitude = ripple.strength * exp(-age / ripple.life) / (1 + radius / 900)
    guard amplitude >= 0.025 else { return false }

    let outer = radius + Self.lead * 3
    let inner = max(0, radius - Self.tail * 4)
    let flip = dt * 18
    forEachCell(around: ripple.centre, reach: outer) { i, away in
      let d = Self.length(away)
      guard d <= outer, d >= inner else { return }
      let s = d - radius
      let height: Double
      let push: Double
      if s >= 0 {
        height = exp(-(s * s) / (Self.lead * Self.lead))
        push = height
      } else {
        let envelope = exp(s / Self.tail)
        let c = cos(s * Self.ringNumber)
        let crest = (1 + c) / 2
        height = envelope * (0.08 + 0.92 * crest * crest)
        push = envelope * c
      }
      let v = amplitude * height
      brightness[i] += v
      if d > 1 { shifts[i] += away * (amplitude * push * Self.push / d) }
      if v > 0.28, Double.random(in: 0..<1, using: &random) < v * flip { takeStep(i) }
    }
    return true
  }

  private func splat(at centre: SIMD2<Double>, radius: Double, strength: Double) {
    let inverse = 1 / (radius * radius)
    forEachCell(around: centre, reach: radius * 2.2) { i, away in
      brightness[i] += strength * exp(-(away * away).sum() * inverse)
    }
  }

  /// Calls `body` with each cell whose centre lies within `reach` of `centre` along both axes, and
  /// the way from `centre` to the cell's: its own centre, without its icon's offset.
  private func forEachCell(
    around centre: SIMD2<Double>, reach: Double, _ body: (Int, SIMD2<Double>) -> Void
  ) {
    guard columns > 0, rows > 0 else { return }
    let c0 = max(0, Int(((centre.x - reach) / Self.cellSide).rounded(.down)))
    let c1 = min(columns - 1, Int(((centre.x + reach) / Self.cellSide).rounded(.down)))
    let r0 = max(0, Int(((centre.y - reach) / Self.cellSide).rounded(.down)))
    let r1 = min(rows - 1, Int(((centre.y + reach) / Self.cellSide).rounded(.down)))
    guard c0 <= c1, r0 <= r1 else { return }
    for row in r0...r1 {
      for column in c0...c1 {
        let cellCentre = SIMD2(
          Double(column) * Self.cellSide + Self.cellSide / 2,
          Double(row) * Self.cellSide + Self.cellSide / 2)
        body(row * columns + column, cellCentre - centre)
      }
    }
  }

  private static func length(_ v: SIMD2<Double>) -> Double { (v * v).sum().squareRoot() }

  private static func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
}

/// A seedable generator, so a test's field is the same on every run.
struct SplitMix64: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
