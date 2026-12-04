/// What a form reopened on a queued write says above its fields.
public enum OutboxNote: Hashable, Sendable {
  /// The last try found no server: nothing to fix, only a connection to wait for.
  case offline
  /// The server refused the write or answered with an error, in its sentence or the phone's.
  case warning(String)
}

extension OutboxItem {
  /// What a form reopened on it says; nil while nothing has been said about it.
  public var note: OutboxNote? {
    if waitsForConnection { return .offline }
    return (failure?.message ?? lastAnswer?.sentence).map(OutboxNote.warning)
  }
}
