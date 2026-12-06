/// How far a finger's flick carries on once it lets go.
enum Flick {
  /// How far a point a second carries, as a scroll view decelerates at its normal rate of 0.998
  /// a millisecond.
  static let reach = 0.998 / (1 - 0.998) / 1000
}
