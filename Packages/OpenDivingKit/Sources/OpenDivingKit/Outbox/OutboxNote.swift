/// What a form reopened on a queued write says above its fields.
public enum OutboxNote: Hashable, Sendable {
  /// The last try found no server: nothing to fix, the write goes once one answers. Whether
  /// that reads as the phone offline or the server unreachable is the route's to say when it is
  /// drawn (``OutboxText/waiting(hasRoute:)``).
  case unreachable
  /// The server refused the write or answered with an error, in its sentence or the phone's.
  case warning(String)
}

extension OutboxItem {
  /// What a form reopened on it says; nil while nothing has been said about it.
  public var note: OutboxNote? {
    if waitsForConnection { return .unreachable }
    return (failure?.message ?? lastAnswer?.sentence).map(OutboxNote.warning)
  }
}
