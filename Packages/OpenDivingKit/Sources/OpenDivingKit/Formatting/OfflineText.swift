import Foundation

/// What the lists and the record pages say when what they show is the phone's copy.
public enum OfflineText {
  /// Above rows, or a dive, shown from the phone's copy: *Last updated Oct 25, 2026, 14:02*.
  public static func lastUpdated(_ at: Date, in timeZone: TimeZone = .current) -> String {
    "Last updated " + DateText.inSentence(DateText.dateTime(at, in: timeZone))
  }

  /// On a record whose edit is queued. A dive's page already shows the edit; a trip's or a
  /// site's shows it once it lands.
  public static let pendingEdit = "Edited on this phone, waiting to sync."
  /// A dive the phone has never opened, which only the server can show.
  public static let diveNotShown =
    "This dive has not been opened on this phone, so it shows once the server can be reached."
  /// A dive site the phone has never opened, which only the server can show.
  public static let siteNotShown =
    "This dive site has not been opened on this phone, so it shows once the server can be"
    + " reached."
  /// A trip the phone has never opened, which only the server can show.
  public static let tripNotShown =
    "This trip has not been opened on this phone, so it shows once the server can be reached."
  /// A gear item the phone has never opened, which only the server can show.
  public static let gearItemNotShown =
    "This gear has not been opened on this phone, so it shows once the server can be reached."
  /// A course the phone has never opened, which only the server can show.
  public static let courseNotShown =
    "This course has not been opened on this phone, so it shows once the server can be reached."
  /// A certification the phone has never opened, which only the server can show.
  public static let certificationNotShown =
    "This certification has not been opened on this phone, so it shows once the server can be"
    + " reached."
  /// A person the phone has never opened, which only the server can show.
  public static let personNotShown =
    "This person has not been opened on this phone, so they show once the server can be"
    + " reached."
  /// A species the phone has never opened, which only the server can show.
  public static let speciesNotShown =
    "This species has not been opened on this phone, so it shows once the server can be"
    + " reached."
  /// A record's dives the phone has not listed — a site's, a trip's, a gear item's, a
  /// course's, a person's or a species' — which only the server can show.
  public static let divesNotShown =
    "These dives have not been listed on this phone, so they show once the server can be"
    + " reached."
  /// The profile's *Dives* never listed, which only the server can show.
  public static let logbookNotShown =
    "Your dives have not been listed on this phone, so they show once the server can be reached."
  /// The profile's *Trips* never listed.
  public static let tripsNotShown =
    "Your trips have not been listed on this phone, so they show once the server can be reached."
  /// More's *Gear* never listed, which only the server can show.
  public static let gearNotShown =
    "Your gear has not been listed on this phone, so it shows once the server can be reached."
  /// The gear sets under *Gear* never listed.
  public static let gearSetsNotShown =
    "Your gear sets have not been listed on this phone, so they show once the server can be"
    + " reached."
  /// A gear item's service never shown: its rules and its history.
  public static let gearServiceNotShown =
    "This gear's service has not been shown on this phone, so it shows once the server can be"
    + " reached."
  /// The profile's *Cards*, or a course's, never listed.
  public static let certificationsNotShown =
    "These certifications have not been listed on this phone, so they show once the server can"
    + " be reached."
  /// More's *Courses* never listed.
  public static let coursesNotShown =
    "Your courses have not been listed on this phone, so they show once the server can be"
    + " reached."
  /// More's *People* never listed.
  public static let peopleNotShown =
    "Your people have not been listed on this phone, so they show once the server can be"
    + " reached."
  /// More's *Contacts* never listed.
  public static let contactsNotShown =
    "Your contacts have not been listed on this phone, so they show once the server can be"
    + " reached."
  /// More's *Aquatic Life* never listed.
  public static let lifeListNotShown =
    "The aquatic life you have logged has not been listed on this phone, so it shows once the"
    + " server can be reached."
  /// A species' *Dive Sites* tab never listed.
  public static let speciesDiveSitesNotShown =
    "The dive sites this species was seen at have not been listed on this phone, so they show"
    + " once the server can be reached."
  /// The species seen on a site's or a trip's dives, never shown.
  public static let speciesSeenNotShown =
    "These species have not been listed on this phone, so they show once the server can be"
    + " reached."
  /// The Sites map's weather bar, where the weather could not be asked for.
  public static let noConnection = "No connection"
  /// The profile card of a dive shown from the phone's copy: profiles are not kept.
  public static let profileNeedsServer =
    "Profiles are not kept on this phone, so this one shows once the server can be reached."
}
