import SwiftUI

/// What a part of a page or a panel says in its place: why it is missing, with *Try again* where
/// `retry` can mend it.
struct PartMessage: View {
  let text: String
  var retry: (() -> Void)?

  init(_ text: String, retry: (() -> Void)? = nil) {
    self.text = text
    self.retry = retry
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(text)
        .font(.subheadline)
        .foregroundStyle(.secondary)
      if let retry {
        Button("Try again", action: retry)
          .brandBorderedButton()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

#Preview {
  PartMessage("The species could not be loaded.") {}
    .padding()
}
