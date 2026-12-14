import OpenDivingKit
import SwiftUI
import UIKit

/// Every icon of ``IconWaves`` at every frame of its step, drawn once a display scale as masks the
/// field tints, so a frame of the field is images rather than a thousand paths. Each is a cell with
/// a margin a side, the icon's 24-unit box ``IconWaves/markSide`` across at its centre; the margin
/// holds the motion and the glow. A fish faces right, and is flipped where it faces left.
enum IconWavesSprites {
  static let margin = 5.0
  static let side = IconWaves.cellSide + 2 * margin

  /// The sprite of `kind` at `frame` of its step.
  static func index(_ kind: IconWaves.Kind, frame: Int) -> Int {
    kind.rawValue * IconWaves.frameCount + frame
  }

  /// Every sprite, by ``index(_:frame:)``: glowing for a crest on a dark ground.
  static func sprites(scale: CGFloat, glowing: Bool) -> [UIImage] {
    let key = Key(scale: scale, glowing: glowing)
    if let sprites = cache[key] { return sprites }
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
    let sprites = IconWaves.Kind.allCases.flatMap { kind in
      (0..<IconWaves.frameCount).map { frame in
        renderer.image { context in
          let cg = context.cgContext
          if glowing {
            cg.setShadow(offset: .zero, blur: 3.5 * scale, color: UIColor.black.cgColor)
          }
          let inset = margin + (IconWaves.cellSide - IconWaves.markSide) / 2
          cg.translateBy(x: inset, y: inset)
          cg.scaleBy(x: IconWaves.markSide / 24, y: IconWaves.markSide / 24)
          draw(kind, step: Double(frame) / Double(IconWaves.frameCount), in: cg)
        }
        .withRenderingMode(.alwaysTemplate)
      }
    }
    cache[key] = sprites
    return sprites
  }

  private struct Key: Hashable {
    let scale: CGFloat
    let glowing: Bool
  }

  private static var cache: [Key: [UIImage]] = [:]

  private static let line = 2.25

  /// `kind` `step` of the way through its motion, which starts and ends at rest, in its 24-unit box.
  private static func draw(_ kind: IconWaves.Kind, step f: Double, in cg: CGContext) {
    cg.setFillColor(UIColor.black.cgColor)
    cg.setStrokeColor(UIColor.black.cgColor)
    cg.setLineWidth(line)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    let sway = sin(2 * .pi * f) * (1 - f)
    switch kind {
    case .mark:
      // One step of the launch splash's climb, which is the logo again at its end.
      for bubble in SplashBubbles.frame(at: f * SplashBubbles.step) where bubble.radius > 0 {
        cg.setAlpha(bubble.opacity)
        cg.setLineWidth(bubble.lineWidth)
        cg.strokeEllipse(in: circle(bubble.x, bubble.y, bubble.radius))
      }
    case .commons:
      // The mark gathers into the spinner for a crossing and back.
      cg.translateBy(x: 12, y: 12)
      cg.setLineWidth(CrossingBubbles.stroke)
      let bubbles = CommonsBubbles.frame(
        elapsed: f * 2 * CrossingBubbles.crossing, blend: sin(.pi * f))
      for (index, (centre, radius)) in bubbles.enumerated() {
        let rect = circle(centre.x, centre.y, radius)
        if index == 0 { cg.fillEllipse(in: rect) }
        cg.strokeEllipse(in: rect)
      }
    case .site:
      // The pin hops.
      cg.translateBy(x: 0, y: -5 * sin(.pi * f))
      stroke(pin, in: cg)
      cg.strokeEllipse(in: circle(14.02, 8.64, 2.2))
      cg.fillEllipse(in: circle(9.9, 13.74, 2))
    case .trip:
      // The case rocks on its wheels.
      rotate(cg, by: 0.3 * sway, about: CGPoint(x: 12, y: 22))
      stroke(suitcase, in: cg)
      cg.strokeEllipse(in: circle(16, 20, 2))
      cg.strokeEllipse(in: circle(8, 20, 2))
    case .fish:
      // The fish darts forward and back, wagging.
      cg.translateBy(x: 5 * sin(.pi * f), y: 0)
      rotate(cg, by: 0.18 * sway, about: CGPoint(x: 12, y: 12))
      stroke(fish, in: cg)
    case .twinset, .tank:
      // The tank bobs as it breathes out: two bubbles leave the valve a beat apart, fading as
      // they rise.
      cg.translateBy(x: 0, y: -1.2 * sin(.pi * f))
      stroke(TankDrawing(kind == .twinset ? .twin : .single).lines, in: cg)
      let vent = kind == .twinset ? CGPoint(x: 12, y: 2) : CGPoint(x: 9, y: 1)
      cg.setLineWidth(2)
      for lag in [0, 0.3] {
        let g = (f - lag) / (1 - lag)
        guard g > 0 else { continue }
        cg.setAlpha(1 - g)
        cg.strokeEllipse(
          in: circle(vent.x + 1.5 * sin(g * .pi * 1.5), vent.y - 8 * g, 1.6 + 1.4 * g))
      }
    }
  }

  private static func stroke(_ path: Path, in cg: CGContext) {
    cg.addPath(path.cgPath)
    cg.strokePath()
  }

  private static func rotate(_ cg: CGContext, by angle: Double, about point: CGPoint) {
    cg.translateBy(x: point.x, y: point.y)
    cg.rotate(by: angle)
    cg.translateBy(x: -point.x, y: -point.y)
  }

  private static func circle(_ x: Double, _ y: Double, _ radius: Double) -> CGRect {
    CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
  }

  /// The app's dive-site pin, without its ring and dot.
  private static let pin = Path { p in
    p.move(to: CGPoint(x: 20, y: 10))
    p.addCurve(
      to: CGPoint(x: 12.601, y: 21.799), control1: CGPoint(x: 20, y: 14.993),
      control2: CGPoint(x: 14.461, y: 20.193))
    p.addArc(
      tangent1End: CGPoint(x: 12, y: 22.251), tangent2End: CGPoint(x: 11.399, y: 21.799),
      radius: 1)
    p.addCurve(
      to: CGPoint(x: 4, y: 10), control1: CGPoint(x: 9.539, y: 20.193),
      control2: CGPoint(x: 4, y: 14.993))
    p.addArc(tangent1End: CGPoint(x: 4, y: 2), tangent2End: CGPoint(x: 12, y: 2), radius: 8)
    p.addArc(tangent1End: CGPoint(x: 20, y: 2), tangent2End: CGPoint(x: 20, y: 10), radius: 8)
  }

  /// Lucide's `luggage`, without its wheels.
  private static let suitcase = Path { p in
    p.move(to: CGPoint(x: 6, y: 20))
    p.addArc(tangent1End: CGPoint(x: 4, y: 20), tangent2End: CGPoint(x: 4, y: 18), radius: 2)
    p.addLine(to: CGPoint(x: 4, y: 8))
    p.addArc(tangent1End: CGPoint(x: 4, y: 6), tangent2End: CGPoint(x: 6, y: 6), radius: 2)
    p.addLine(to: CGPoint(x: 18, y: 6))
    p.addArc(tangent1End: CGPoint(x: 20, y: 6), tangent2End: CGPoint(x: 20, y: 8), radius: 2)
    p.addLine(to: CGPoint(x: 20, y: 18))
    p.addArc(tangent1End: CGPoint(x: 20, y: 20), tangent2End: CGPoint(x: 18, y: 20), radius: 2)
    p.move(to: CGPoint(x: 8, y: 18))
    p.addLine(to: CGPoint(x: 8, y: 4))
    p.addArc(tangent1End: CGPoint(x: 8, y: 2), tangent2End: CGPoint(x: 10, y: 2), radius: 2)
    p.addLine(to: CGPoint(x: 14, y: 2))
    p.addArc(tangent1End: CGPoint(x: 16, y: 2), tangent2End: CGPoint(x: 16, y: 4), radius: 2)
    p.addLine(to: CGPoint(x: 16, y: 18))
    p.move(to: CGPoint(x: 10, y: 20))
    p.addLine(to: CGPoint(x: 14, y: 20))
  }

  /// Lucide's `fish`.
  private static let fish = Path { p in
    // The body.
    p.move(to: CGPoint(x: 6.5, y: 12))
    p.addCurve(
      to: CGPoint(x: 15, y: 6), control1: CGPoint(x: 7.44, y: 8.54),
      control2: CGPoint(x: 11.44, y: 6))
    p.addCurve(
      to: CGPoint(x: 22, y: 12), control1: CGPoint(x: 18.56, y: 6),
      control2: CGPoint(x: 21.06, y: 8.54))
    p.addCurve(
      to: CGPoint(x: 15, y: 18), control1: CGPoint(x: 21.06, y: 15.47),
      control2: CGPoint(x: 18.56, y: 18))
    p.addCurve(
      to: CGPoint(x: 6.5, y: 12), control1: CGPoint(x: 11.44, y: 18),
      control2: CGPoint(x: 7.44, y: 15.47))
    p.closeSubpath()
    // The eye.
    p.move(to: CGPoint(x: 18, y: 12))
    p.addLine(to: CGPoint(x: 18, y: 12.5))
    // The gill.
    p.move(to: CGPoint(x: 16, y: 17.93))
    p.addArc(
      tangent1End: CGPoint(x: 11.471, y: 12), tangent2End: CGPoint(x: 16, y: 6.07), radius: 9.77)
    // The tail.
    p.move(to: CGPoint(x: 7, y: 10.67))
    p.addCurve(
      to: CGPoint(x: 2.73, y: 5.5), control1: CGPoint(x: 7, y: 8),
      control2: CGPoint(x: 5.58, y: 5.97))
    p.addCurve(
      to: CGPoint(x: 2.96, y: 12), control1: CGPoint(x: 1.73, y: 7),
      control2: CGPoint(x: 1.73, y: 10.5))
    p.addCurve(
      to: CGPoint(x: 2.73, y: 18.5), control1: CGPoint(x: 1.72, y: 13.5),
      control2: CGPoint(x: 1.72, y: 17))
    p.addCurve(
      to: CGPoint(x: 7, y: 13.33), control1: CGPoint(x: 5.58, y: 18.03),
      control2: CGPoint(x: 7, y: 16))
    // The fins.
    p.move(to: CGPoint(x: 10.46, y: 7.26))
    p.addCurve(
      to: CGPoint(x: 8, y: 3), control1: CGPoint(x: 10.2, y: 5.88),
      control2: CGPoint(x: 9.17, y: 4.24))
    p.addLine(to: CGPoint(x: 13.8, y: 3))
    p.addArc(
      tangent1End: CGPoint(x: 15.506, y: 3), tangent2End: CGPoint(x: 16.01, y: 6.07), radius: 2)
    p.addLine(to: CGPoint(x: 16.01, y: 6.07))
    p.move(to: CGPoint(x: 16.01, y: 17.93))
    p.addLine(to: CGPoint(x: 15.78, y: 19.33))
    p.addArc(
      tangent1End: CGPoint(x: 15.506, y: 21), tangent2End: CGPoint(x: 13.8, y: 21), radius: 2)
    p.addLine(to: CGPoint(x: 9.5, y: 21))
    p.addArc(
      tangent1End: CGPoint(x: 10.99, y: 19.31), tangent2End: CGPoint(x: 10.99, y: 17.02),
      radius: 5.96)
  }
}
