/// What the merge sheet and the suggestion say, the web's words. None states the server's
/// thresholds: the surface times on the list are the figures, and a number here would be a second
/// home for the rule.
public enum DiveMergeText {
  public static let intro =
    "The dives that look like one dive are already picked. Check or uncheck a dive to change "
    + "where the merged dive starts and ends."

  public static let pickAnother = "Pick at least one more dive to merge with this one."

  public static let keptSeparate =
    "Kept separate. These dives will not be suggested for merging again."

  public static let keepFailed = "These dives could not be kept separate. Please try again."

  public static let mergeFailed = "These dives could not be merged. Please try again."

  /// The server's sentence where it gave one — a merge it refused says which dive and why — and
  /// otherwise why it could not be reached, or `fallback`.
  public static func failure(_ error: APIError, fallback: String) -> String {
    switch error {
    case .http(_, let message?): message
    case .unreachable(let failure): failure.message
    default: fallback
    }
  }

  /// The name a computer goes by where its files named none.
  public static let unnamedDevice = "Unnamed computer"

  /// `6 dives`, `1 dive`.
  public static func diveCount(_ count: Int) -> String {
    count == 1 ? "1 dive" : "\(count) dives"
  }

  /// `6 dives become dive #210`.
  public static func headline(count: Int, survivor: Int) -> String {
    "\(diveCount(count)) become dive #\(survivor)"
  }

  /// `4min at the surface`, or `Less than a minute at the surface`.
  public static func surfaceTime(seconds: Int) -> String {
    seconds < 60
      ? "Less than a minute at the surface" : DateText.minutes(seconds: seconds) + " at the surface"
  }

  /// `This dive and 5 others look like one dive`, `likely` counting this dive.
  public static func suggestionHeading(likely: Int) -> String {
    let others = likely - 1
    return "This dive and \(others) \(others == 1 ? "other" : "others") look like one dive"
  }

  /// `6 dives between 10:41 and 11:31.`
  public static func suggestionSpan(count: Int, from start: String, to end: String) -> String {
    "\(diveCount(count)) between \(start) and \(end)."
  }

  /// What a merge into dive `#number` moves and deletes, with `count` dives in it.
  public static func consequences(survivor number: Int, count: Int) -> String {
    let others = count - 1
    let deleted =
      others == 1
      ? "The other dive is deleted for good." : "The other \(others) dives are deleted for good."
    return "Recordings, cylinders, sites, gear, species, people, tags and notes all move to dive "
      + "#\(number), the earliest. \(deleted) Each recording keeps its own oxygen-exposure "
      + "readings rather than having them combined."
  }

  /// `6 dives merged. They are now dive #210.`
  public static func merged(count: Int, survivor: Int) -> String {
    "\(diveCount(count)) merged. They are now dive #\(survivor)."
  }
}
