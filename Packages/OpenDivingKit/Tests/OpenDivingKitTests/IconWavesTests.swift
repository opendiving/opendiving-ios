import Foundation
import Testing

@testable import OpenDivingKit

struct IconWavesTests {
  private static let frame = 1.0 / 60

  private func field() -> IconWaves { IconWaves(width: 402, height: 874, seed: 7) }

  /// Frames every sixtieth of a second from `start`, `seconds` long.
  private func run(_ waves: IconWaves, from start: Double, for seconds: Double, calm: Bool = false)
  {
    for k in 0...Int(seconds / Self.frame) {
      waves.advance(to: start + Double(k) * Self.frame, calm: calm)
    }
  }

  private func length(_ v: SIMD2<Double>) -> Double { (v * v).sum().squareRoot() }

  /// The lit cell drawn brightest, and its distance from `point`.
  private func brightest(_ waves: IconWaves, from point: SIMD2<Double>) -> (UInt8, Double) {
    let i = waves.lit.max { waves.levels[$0] < waves.levels[$1] }!
    return (waves.levels[i], length(waves.centre(of: i) - waves.cells[i].offset - point))
  }

  @Test func theCellsCoverTheSize() {
    let waves = field()
    #expect(waves.columns == 23)
    #expect(waves.rows == 49)
    #expect(waves.cells.count == 23 * 49)
  }

  @Test func everyIconStaysInsideItsCell() {
    for cell in field().cells {
      let half = IconWaves.markSide * cell.scale / 2
      #expect(abs(cell.offset.x) + half <= IconWaves.cellSide / 2)
      #expect(abs(cell.offset.y) + half <= IconWaves.cellSide / 2)
    }
  }

  @Test func everyKindIsMixedInAndOnlyAFishFacesLeft() {
    let cells = IconWaves(width: 2000, height: 2000, seed: 3).cells
    let marks = cells.filter { $0.kind == .mark }.count
    #expect(Double(marks) / Double(cells.count) > 0.28)
    #expect(Double(marks) / Double(cells.count) < 0.36)
    for kind in IconWaves.Kind.allCases { #expect(cells.contains { $0.kind == kind }) }
    #expect(cells.contains { $0.isMirrored })
    #expect(cells.allSatisfy { !$0.isMirrored || $0.kind == .fish })
  }

  @Test func aTouchSendsARingOut() {
    let waves = field()
    let point = SIMD2(201.0, 437.0)
    waves.advance(to: 100, calm: false)
    waves.touch(at: point, time: 100, calm: false)
    run(waves, from: 100, for: 0.3)
    let (level, distance) = brightest(waves, from: point)
    #expect(level > 12)
    #expect(abs(distance - 162) < 30)
  }

  @Test func theRingsSetTheIconsTheyPassTakingAStep() {
    let waves = field()
    waves.touch(at: SIMD2(201, 437), time: 100, calm: false)
    var stepped = Set<Int>()
    for k in 0...60 {
      waves.advance(to: 100 + Double(k) * Self.frame, calm: false)
      stepped.formUnion(waves.lit.filter { waves.frames[$0] > 0 })
      #expect(waves.lit.allSatisfy { Int(waves.frames[$0]) < IconWaves.frameCount })
    }
    #expect(stepped.count > 20)
  }

  @Test func aRippleFadesAway() {
    let waves = field()
    waves.touch(at: SIMD2(201, 437), time: 100, calm: false)
    run(waves, from: 100, for: 1)
    #expect(waves.isRippling)
    run(waves, from: 101, for: 5)
    #expect(!waves.isRippling)
  }

  @Test func aCalmTouchGlowsWhereItLandsAndSetsNothingMoving() {
    let waves = field()
    let point = SIMD2(201.0, 437.0)
    waves.touch(at: point, time: 100, calm: true)
    for k in 0...18 {
      waves.advance(to: 100 + Double(k) * Self.frame, calm: true)
      #expect(waves.lit.allSatisfy { waves.frames[$0] == 0 && waves.shifts[$0] == .zero })
    }
    // The cell under the touch, and those a ring would have reached by now.
    let touched = 24 * waves.columns + 11
    #expect(waves.levels[touched] > 8)
    for i in waves.lit where length(waves.centre(of: i) - point) > 250 {
      #expect(waves.levels[i] <= 3)
    }
    run(waves, from: 101, for: 2, calm: true)
    #expect(!waves.isRippling)
  }

  @Test func calmCausticsStandStill() {
    let waves = field()
    waves.advance(to: 100, calm: true)
    let first = waves.lit.map { waves.levels[$0] }
    let lit = waves.lit
    run(waves, from: 100, for: 3, calm: true)
    #expect(waves.lit == lit)
    #expect(waves.lit.map { waves.levels[$0] } == first)
  }

  @Test func theCausticsDriftOtherwise() {
    let waves = field()
    waves.advance(to: 100, calm: false)
    let lit = waves.lit
    #expect(!lit.isEmpty)
    run(waves, from: 100, for: 3)
    #expect(waves.lit != lit)
  }

  @Test func aDragLeavesAWakeEverySpacing() {
    let waves = field()
    waves.touch(at: SIMD2(100, 400), time: 100, calm: false)
    waves.drag(to: SIMD2(160, 400), time: 100.05, calm: false)
    #expect(waves.ripples.count == 1)
    waves.drag(to: SIMD2(230, 400), time: 100.1, calm: false)
    #expect(waves.ripples.count == 2)
    waves.endDrag()
    waves.drag(to: SIMD2(400, 400), time: 100.15, calm: false)
    #expect(waves.ripples.count == 2)
  }

  @Test func theRipplesAreCapped() {
    let waves = field()
    for k in 0..<60 { waves.touch(at: SIMD2(201, 437), time: 100 + Double(k) * 0.01, calm: false) }
    #expect(waves.ripples.count == 48)
  }

  @Test func anEmptyFieldDrawsNothing() {
    let waves = IconWaves(width: 0, height: 0)
    waves.touch(at: .zero, time: 100, calm: false)
    run(waves, from: 100, for: 0.5)
    #expect(waves.lit.isEmpty)
  }
}
