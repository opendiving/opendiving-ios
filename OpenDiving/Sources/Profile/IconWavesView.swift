import OpenDivingKit
import SwiftUI

/// ``IconWaves`` drawn on a ground of its own: the app's icons in faint grey, lit coral in the
/// light and teal in the dark where the caustics and the ripples pass, which start wherever it is
/// touched. Under Reduce Motion it stands still but for the glow a touch leaves.
struct IconWavesView: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.displayScale) private var displayScale
  @State private var waves: IconWaves?
  @State private var isDragging = false
  /// A touch's glow is fading, under Reduce Motion, which draws no frames otherwise.
  @State private var isGlowing = false
  /// Counts touches under Reduce Motion, each of which keeps the glow drawn a while longer.
  @State private var glows = 0

  var body: some View {
    let palette = Palette(colorScheme)
    ZStack {
      palette.ground
      if let waves {
        let sprites = IconWavesSprites.sprites(scale: displayScale, glowing: false)
        let glowing =
          colorScheme == .dark
          ? IconWavesSprites.sprites(scale: displayScale, glowing: true) : nil
        // Every icon at rest, drawn once; the frames draw over what they light.
        Canvas { context, _ in
          var images = Images(sprites, in: context)
          for i in waves.cells.indices {
            draw(i, of: waves, level: 0, frame: 0, shift: .zero, palette, &images, in: &context)
          }
        }
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion && !isGlowing)) {
          timeline in
          Canvas { context, _ in
            waves.advance(to: timeline.date.timeIntervalSinceReferenceDate, calm: reduceMotion)
            drawLit(waves, palette, sprites: sprites, glowing: glowing, in: &context)
          }
        }
      }
    }
    .onGeometryChange(for: CGSize.self) {
      $0.size
    } action: {
      waves = IconWaves(width: $0.width, height: $0.height)
    }
    .contentShape(.rect)
    .gesture(touch)
    .task(id: glows) {
      guard glows > 0 else { return }
      // Past the longest a calm glow lasts.
      try? await Task.sleep(for: .seconds(2))
      if !Task.isCancelled { isGlowing = false }
    }
    .accessibilityHidden(true)
  }

  private var touch: some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { value in
        guard let waves else { return }
        let point = SIMD2(Double(value.location.x), Double(value.location.y))
        let now = Date.now.timeIntervalSinceReferenceDate
        if isDragging {
          waves.drag(to: point, time: now, calm: reduceMotion)
        } else {
          isDragging = true
          waves.touch(at: point, time: now, calm: reduceMotion)
        }
        if reduceMotion {
          isGlowing = true
          glows += 1
        }
      }
      .onEnded { _ in
        isDragging = false
        waves?.endDrag()
      }
  }

  /// The cells the frame lights, each on the ground over its icon at rest.
  private func drawLit(
    _ waves: IconWaves, _ palette: Palette, sprites: [UIImage], glowing: [UIImage]?,
    in context: inout GraphicsContext
  ) {
    guard !waves.lit.isEmpty else { return }
    var ground = Path()
    for i in waves.lit {
      let centre = waves.centre(of: i) - waves.cells[i].offset
      ground.addRect(
        CGRect(
          x: centre.x - IconWaves.cellSide / 2, y: centre.y - IconWaves.cellSide / 2,
          width: IconWaves.cellSide, height: IconWaves.cellSide))
    }
    // Every lit cell cleared before any is drawn, so no glow is cut off by its neighbour's clear.
    context.fill(ground, with: .color(palette.ground))
    var images = Images(sprites, in: context)
    var blooms = glowing.map { Images($0, in: context) }
    let top = Double(IconWaves.levelCount - 1)
    for i in waves.lit {
      let level = Int(waves.levels[i])
      let frame = Int(waves.frames[i])
      // A dark ground lets a crest bloom; on a light one the same blur reads as a smudge.
      let bloom = (Double(level) / top - 0.5) / 0.5
      if bloom > 0, blooms != nil {
        var faded = context
        faded.opacity = bloom
        draw(
          i, of: waves, level: level, frame: frame, shift: waves.shifts[i], palette, &blooms!,
          in: &faded)
      }
      draw(
        i, of: waves, level: level, frame: frame, shift: waves.shifts[i], palette, &images,
        in: &context)
    }
  }

  private func draw(
    _ i: Int, of waves: IconWaves, level: Int, frame: Int, shift: SIMD2<Double>,
    _ palette: Palette, _ images: inout Images, in context: inout GraphicsContext
  ) {
    let cell = waves.cells[i]
    let centre = waves.centre(of: i) + shift
    let side = IconWavesSprites.side * cell.scale
    let rect = CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
    var image = images[IconWavesSprites.index(cell.kind, frame: frame)]
    image.shading = .color(palette.levels[level])
    if cell.isMirrored {
      var flipped = context
      flipped.translateBy(x: centre.x, y: 0)
      flipped.scaleBy(x: -1, y: 1)
      flipped.translateBy(x: -centre.x, y: 0)
      flipped.draw(image, in: rect)
    } else {
      context.draw(image, in: rect)
    }
  }

  /// The sprites resolved for one canvas as each is first drawn.
  private struct Images {
    let sprites: [UIImage]
    let context: GraphicsContext
    var resolved: [GraphicsContext.ResolvedImage?]

    init(_ sprites: [UIImage], in context: GraphicsContext) {
      self.sprites = sprites
      self.context = context
      resolved = Array(repeating: nil, count: sprites.count)
    }

    subscript(index: Int) -> GraphicsContext.ResolvedImage {
      mutating get {
        if let image = resolved[index] { return image }
        let image = context.resolve(Image(uiImage: sprites[index]))
        resolved[index] = image
        return image
      }
    }
  }

  /// The ground and the icons' colour at each level, from rest to a crest.
  private struct Palette {
    let ground: Color
    let levels: [Color]

    init(_ scheme: ColorScheme) {
      let dark = scheme == .dark
      ground = dark ? Self.darkGround : Self.lightGround
      levels = dark ? Self.darkLevels : Self.lightLevels
    }

    private static let lightGround = Color(red: 247 / 255, green: 247 / 255, blue: 248 / 255)
    private static let darkGround = Color(red: 22 / 255, green: 22 / 255, blue: 24 / 255)

    // Stops of (level, red, green, blue, opacity), grey at rest. The coral deepens to its crest on
    // the light ground; the teal is the brand's, brightening to its accent and on to white on the
    // dark.
    private static let lightLevels = levels([
      (0, 70, 80, 100, 0.05), (0.25, 244, 150, 118, 0.55), (0.55, 255, 110, 60, 0.92),
      (1, 190, 62, 24, 1),
    ])
    private static let darkLevels = levels([
      (0, 150, 160, 182, 0.055), (0.2, 0, 110, 110, 0.5), (0.5, 40, 170, 170, 0.9),
      (0.8, 97, 209, 209, 1), (1, 232, 255, 253, 1),
    ])

    private static func levels(
      _ stops: [(Double, Double, Double, Double, Double)]
    ) -> [Color] {
      (0..<IconWaves.levelCount).map { level in
        let t = Double(level) / Double(IconWaves.levelCount - 1)
        let upper = stops.firstIndex { $0.0 >= t } ?? stops.count - 1
        let a = stops[max(upper - 1, 0)]
        let b = stops[upper]
        let k = b.0 > a.0 ? min(max((t - a.0) / (b.0 - a.0), 0), 1) : 1
        return Color(
          .sRGB, red: (a.1 + (b.1 - a.1) * k) / 255, green: (a.2 + (b.2 - a.2) * k) / 255,
          blue: (a.3 + (b.3 - a.3) * k) / 255, opacity: a.4 + (b.4 - a.4) * k)
      }
    }
  }
}

#Preview {
  IconWavesView()
    .ignoresSafeArea()
}
