import SwiftUI

extension View {
  /// Says `failure` under `title` while there is one, and clears it once read.
  func failureAlert(_ title: String, _ failure: Binding<String?>) -> some View {
    alert(
      title,
      isPresented: Binding(
        get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(failure.wrappedValue ?? "")
    }
  }
}

#Preview {
  @Previewable @State var failure: String? = "The phone could not keep this change."
  Button("Fail") { failure = "The phone could not keep this change." }
    .failureAlert("Not saved", $failure)
}
