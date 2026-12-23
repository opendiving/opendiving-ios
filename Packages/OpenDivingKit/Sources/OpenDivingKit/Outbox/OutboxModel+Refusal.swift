extension OutboxModel {
  /// Queues `operations` in order; why the phone could not keep them, where it refused one.
  public func queueOrReason(_ operations: [OutboxOperation]) -> String? {
    do {
      for operation in operations { try queue(operation) }
      return nil
    } catch {
      return Self.refusal(error)
    }
  }

  /// Why a write could not be queued or changed, as the screen that tried says it.
  nonisolated static func refusal(_ error: any Error) -> String {
    switch error as? OutboxError {
    case .noAccount:
      "Your account has not loaded yet, so this cannot be kept. Try again in a moment."
    case .notEditable:
      "This is being sent, or may already have reached the server, so it can no longer be changed."
    default:
      "This could not be saved on the phone. Try again."
    }
  }
}
