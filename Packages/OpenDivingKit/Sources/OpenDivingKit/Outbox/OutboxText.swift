/// The phone's own sentences about the queue. The server's are shown as it wrote them.
public enum OutboxText {
  /// A success whose body this version could not read: the record exists, the item is done.
  public static let landedUnreadable = "Saved, but this version could not read the server's answer."
  /// A queued change or discard of a draft that another device had finished or discarded.
  public static let draftGone = "The draft was finished or discarded on another device."
  /// A keyed create answered 410 with no sentence of its own.
  public static let createdThenDeleted =
    "It was saved, then deleted on another device before this phone heard back."
  /// A card image whose bytes are no longer on the phone.
  public static let cardImageMissing =
    "The image is no longer on this phone. Pick it again from the certification."
  /// An item file this build cannot read.
  public static let unreadableItem = "Saved by another version of the app"
  /// A write naming a record that was discarded before it could be sent.
  public static let namesNothing = "It changes a record that was never saved to the server."
  /// Over *Sync*, and over a form opened on a write whose last try found no server, while the
  /// phone has no route.
  public static let offline = "Offline"
  public static let offlineDetail = "Saved changes will be synced when you connect to the internet"
  /// Over a form opened on a write whose last try found no server, while the phone has a route.
  public static let serverUnreachable = "Server unreachable"
  public static let serverUnreachableDetail =
    "Saved changes will be synced once the server can be reached"

  /// What a form says over a write whose last try found no server: that the phone is offline,
  /// or, with a route, that the server could not be reached.
  public static func waiting(hasRoute: Bool) -> (title: String, detail: String) {
    hasRoute ? (serverUnreachable, serverUnreachableDetail) : (offline, offlineDetail)
  }

  /// A write moved out of another account's stores that is about that account's record.
  public static func writtenForAnotherAccount(_ label: String?) -> String {
    let whom = label.map { "for \($0)" } ?? "for the account last signed in here"
    return
      "Written \(whom) before your account was known, so it has nothing here to change."
  }
}
