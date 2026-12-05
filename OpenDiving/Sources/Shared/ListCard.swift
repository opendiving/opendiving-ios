import SwiftUI

/// A form's section on a page that scrolls rather than lists: each of its views a row, inset and
/// at least as tall as a form's row, with a form's rule between them.
struct ListCard<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Group(subviews: content) { rows in
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
          row
            .padding(.horizontal, Self.sideInset)
            .padding(.vertical, Self.verticalInset)
            .frame(maxWidth: .infinity, minHeight: Self.minRowHeight, alignment: .leading)
            // Over the row's top rather than between rows, so a row stands as tall as a form's.
            .overlay(alignment: .top) {
              if index > 0 {
                ListRowDivider(leading: Self.sideInset, trailing: Self.ruleTrailingInset)
              }
            }
        }
      }
    }
    .background(Color.cardFill, in: .formSection)
  }

  // A form's row as each system draws it, measured: from iOS 26 a 52-point row, its content and
  // its rule 16 in from either side; before, a 44-point row, 20 in, its rule running to the edge.
  fileprivate static var sideInset: CGFloat {
    if #available(iOS 26, *) { 16 } else { 20 }
  }

  private static var verticalInset: CGFloat {
    if #available(iOS 26, *) { 15 } else { 11 }
  }

  private static var minRowHeight: CGFloat {
    if #available(iOS 26, *) { 52 } else { 44 }
  }

  private static var ruleTrailingInset: CGFloat {
    if #available(iOS 26, *) { 16 } else { 0 }
  }
}

extension View {
  /// Stands the view in from a card's edge as far as a card's rows stand, so it lines up with
  /// their text rather than with the cards' edge.
  func cardTextInset() -> some View {
    padding(.horizontal, ListCard<EmptyView>.sideInset)
  }
}

#Preview {
  ScrollView {
    ListCard {
      FactRow(label: "Dives logged", value: "212")
      FactRow(label: "Max depth", value: "38.2 m")
      FactRow(label: "Notes", value: "Renewed at the counter in Dahab.", isWide: true)
    }
    .padding()
  }
  .background(Color.pageBackground)
}
