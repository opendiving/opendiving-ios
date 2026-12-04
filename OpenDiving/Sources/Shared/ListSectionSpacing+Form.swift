import SwiftUI

extension ListSectionSpacing {
  /// The space a form keeps between its sections. A list's own default, 17.5 points on iOS 27, is
  /// half a pixel on a 3× screen: every other section then sits on the half pixel, its rows round
  /// up or down to the grid as they fall, and two that round apart leave a line of the list's
  /// background between them. iOS 18's default falls on the grid.
  static var form: ListSectionSpacing {
    if #available(iOS 26, *) {
      .custom(18)
    } else {
      .default
    }
  }
}
