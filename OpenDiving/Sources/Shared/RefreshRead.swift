import SwiftUI

/// What a pull runs. The pull lets go at once and the page shows its own spinner until the read
/// answers: while a refresh holds its gap open SwiftUI draws the page lowered by it but hit-tests
/// the page where it rests, so a tap lands on whatever lies beneath at rest — a tab's tap opens
/// the row under it. The read runs in a task of its own, which no redraw of the page cancels.
@MainActor
enum RefreshRead {
  /// Runs `action` unless a read is on its way already, with `isRefreshing` true until it answers.
  static func start(_ isRefreshing: Binding<Bool>, _ action: @escaping @MainActor () async -> Void)
  {
    guard !isRefreshing.wrappedValue else { return }
    isRefreshing.wrappedValue = true
    Task {
      await action()
      isRefreshing.wrappedValue = false
    }
  }
}
