import SwiftUI

extension View {
  /// Insets one edge of a list row by `length`, or by the list's own inset where it is nil, and
  /// leaves the other three as the list draws them, which differ by system. Before iOS 26 they are
  /// written out as measured there: 11 points above and below, 20 at the sides.
  @ViewBuilder func listRowInset(_ edge: Edge, _ length: CGFloat?) -> some View {
    if #available(iOS 26, *) {
      listRowInsets(Edge.Set(edge), length)
    } else if let length {
      listRowInsets(
        EdgeInsets(
          top: edge == .top ? length : 11, leading: edge == .leading ? length : 20,
          bottom: edge == .bottom ? length : 11, trailing: edge == .trailing ? length : 20))
    } else {
      self
    }
  }
}
