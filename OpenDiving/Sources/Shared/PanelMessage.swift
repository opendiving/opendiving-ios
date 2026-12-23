import SwiftUI

/// What a part of the panel says in its place: why it is missing, with *Try again* where `retry`
/// can mend it.
struct PanelMessage: View {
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
  PanelMessage("The species could not be loaded.") {}
    .padding()
}
