import SwiftUI

/// A line of text on one row.
struct InlineTextField: View {
  let title: String
  let placeholder: String
  let text: Binding<String>
  var error: String?
  var keyboard: UIKeyboardType = .default
  var contentType: UITextContentType?
  /// Usernames, emails and web addresses are typed as they are.
  var verbatim = false

  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      InlineField(title, focus: $focused) {
        TextField(placeholder, text: text)
          .keyboardType(keyboard)
          .textContentType(contentType)
          .textInputAutocapitalization(verbatim ? .never : nil)
          .autocorrectionDisabled(verbatim)
          .focused($focused)
      }
      if let error { FieldMessage(error) }
    }
  }
}

#Preview {
  @Previewable @State var text = ""
  Form {
    InlineTextField(title: "Instructor number", placeholder: "", text: $text)
  }
}
