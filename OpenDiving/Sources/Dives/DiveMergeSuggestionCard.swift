import OpenDivingKit
import SwiftUI

/// Below a dive's hero where the server thinks it one of several pieces a computer logged apart:
/// how many, between when, and the two answers — review and merge them, or keep them separate,
/// which stops the suggestion. States no threshold: the surface times are on the sheet's list.
struct DiveMergeSuggestionCard: View {
  let suggestion: DiveMergeSuggestion
  let isKeepingSeparate: Bool
  let error: String?
  let review: () -> Void
  let keepSeparate: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Image(.merge)
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(suggestion.heading)
            .font(.subheadline.weight(.semibold))
          Text(suggestion.span)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
      }
      // Across the card, each as wide as its label at least; over each other where both do not fit.
      ViewThatFits(in: .horizontal) {
        EqualPaddingRow(spacing: 8) { buttons }
        VStack(spacing: 8) { buttons }
      }
      .controlSize(.small)
      .disabled(isKeepingSeparate)
      if let error {
        Text(error)
          .font(.footnote)
          .foregroundStyle(Color.danger)
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.cardFill, in: .formSection)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Merge suggestion")
  }

  @ViewBuilder private var buttons: some View {
    Button(action: keepSeparate) {
      HStack(spacing: 6) {
        if isKeepingSeparate {
          BubbleSpinner()
            .controlSize(.mini)
        }
        Text("Keep them separate")
      }
      .frame(maxWidth: .infinity)
    }
    .brandBorderedButton(.danger)
    Button(action: review) {
      Text("Review and merge")
        .frame(maxWidth: .infinity)
    }
    .brandBorderedButton()
  }
}

#Preview {
  DiveMergeSuggestionCard(
    suggestion: DiveMergeSuggestion(
      heading: "This dive and 5 others look like one dive",
      span: "6 dives between 10:41 and 11:31."),
    isKeepingSeparate: false, error: nil, review: {}, keepSeparate: {}
  )
  .padding()
  .background(Color.pageBackground)
}
