import Foundation

/// The words of the *Dive Computers* screen, a computer's page and a download's notifications.
public enum DiveComputerText {
  public static let connect = "Connect a dive computer"
  /// Starts the search for a computer to pair.
  public static let pair = "Pair a dive computer"
  public static let screenTitle = "Dive Computers"
  public static let pairedHeading = "Paired Computers"
  /// Opens the import, for the files a computer's own app or desktop software saves.
  public static let importFiles = "Import files"
  public static let importFilesFooter =
    "Bring in the dives a dive computer's own app or desktop software has saved to a file."
  public static let scanningHeading = "Looking for Dive Computers"
  public static let scanningInstruction =
    "Wake your dive computer and turn on its Bluetooth, then keep it next to the phone."
  public static let bluetoothOff = "Bluetooth is off. Turn it on to find your dive computer."
  public static let bluetoothRefused =
    "This app is not allowed to use Bluetooth. Allow it in the Settings app to find your dive"
    + " computer."
  public static let openSettings = "Open Settings"
  public static let accountLoading =
    "Your account is still loading; connect the dive computer again in a moment."
  public static let lockHint = "You can lock the phone. The download keeps going."
  public static let noDives = "No dives on this computer."
  public static let timeZoneQuestion = "Which time zone were these dives in?"
  public static let connecting = "Connecting"
  /// Once the computer is identified, until the download starts.
  public static let reading = "Reading"

  // MARK: - The list

  /// *Last downloaded 12 October*: a computer's line once a download of it was kept.
  public static func lastDownloaded(_ day: Date, in zone: TimeZone = .current) -> String {
    "Last downloaded \(Self.day(day, in: zone))"
  }

  public static let noDivesYet = "No dives downloaded yet"
  public static let automaticOff = "Automatic download is off"
  public static let lastUnfinished = "The last download did not finish"
  /// A computer's line while *Download automatically* is on and it awaits its question on the
  /// account, and what the profile's button says of its mark.
  public static let awaitsQuestion = "Choose which dives to download"
  public static let waitingUntilFree = "Waiting until this computer is free"
  public static let waitingToReconnect = "Waiting for this computer to reconnect"

  /// Under the list once more than one computer is paired.
  public static let orderFooter =
    "When more than one computer recorded a dive, the recording from the highest one in this list"
    + " is shown by default. Dives already in your logbook keep the recording they show."

  public static let orderQuestion = "Which computer comes first?"
  public static let orderQuestionDetail =
    "When both record the same dive, the recording from the first computer is shown by default."

  public static let allowNotifications = "Allow notifications"
  public static let notificationsSentence =
    "A notification tells you when new dives are in your logbook."

  // MARK: - A computer's downloads

  public static let downloadAutomatically = "Download automatically"
  public static let downloadAutomaticallyFooter =
    "The phone downloads new dives each time this computer connects, even when the phone is"
    + " locked. The dives are imported into your logbook without a review. This stops if you"
    + " swipe the app away, and it can stop after you turn Bluetooth off or use flight mode."
    + " Open the app to start it again."
  /// Above that footer while the switch is on and the computer awaits its question on the
  /// account.
  public static let awaitsQuestionFooter =
    "Automatic download starts once you choose which dives to download from this computer."
  public static let downloadNew = "Download new dives"
  /// For a computer whose family lists nothing before reading it: every dive on it, the
  /// fingerprint set aside.
  public static let downloadAll = "Download all dives"
  /// Lists every dive on the computer that the logbook lacks or holds without the computer's
  /// original download, to choose from.
  public static let chooseDives = "Choose dives to download"

  // MARK: - Which dives to download

  /// Asked once a computer new to the account has listed its dives.
  public static let diveQuestion = "Which dives do you want to download?"

  /// *Download all 12 dives*, *Download 1 dive*: every dive the question counts.
  public static func downloadAllListed(_ dives: Int) -> String {
    dives == 1 ? "Download 1 dive" : "Download all \(dives) dives"
  }

  /// The notification's body where a computer that awaits the question connected.
  public static func connectedAwaitingQuestion(_ computer: String) -> String {
    "\(computer) connected. Automatic download starts once you choose."
  }

  public static let chooseFromList = "Choose dives"
  public static let onlyFutureDives = "Only future dives"

  /// *12 dives on this computer are not in your logbook.*
  public static func notInLogbook(_ dives: Int) -> String {
    "\(NumberText.count(dives, "dive")) on this computer \(dives == 1 ? "is" : "are") not in your logbook."
  }

  /// *3 dives in your logbook can be updated with data from this computer.*: those the logbook
  /// holds without the computer's original download.
  public static func canBeUpdated(_ dives: Int) -> String {
    "\(NumberText.count(dives, "dive")) in your logbook can be updated with data from this computer."
  }

  /// *12 dives on this computer.*, where the server did not say which the logbook holds.
  public static func onComputerUnchecked(_ dives: Int) -> String {
    "\(NumberText.count(dives, "dive")) on this computer."
  }

  /// Beneath the question or the list, where the server did not say which dives the logbook
  /// holds.
  public static let logbookNotChecked =
    "Your logbook could not be checked, so some of these dives may already be in it."

  /// *Downloading them takes about 40 minutes.*
  public static func downloadTakes(_ seconds: TimeInterval, dives: Int) -> String {
    "Downloading \(dives == 1 ? "it" : "them") takes \(about(seconds))."
  }

  /// The heading of the list's dives the logbook lacks, or of every dive it lists where the
  /// server did not say which the logbook holds.
  public static let notInLogbookHeading = "Dives not in your logbook"
  public static let onComputerHeading = "Dives on this computer"
  /// The heading of the list's dives the logbook holds without the computer's original download,
  /// after those it lacks, and the line beneath it.
  public static let toUpdateHeading = "Dives to update"
  public static let toUpdateLine =
    "These dives are already in your logbook. Downloading them adds data from this computer."
    + " No new dives are made."
  public static let chooseAll = "Choose all"
  public static let chooseNone = "Choose none"

  /// *3 of 12 dives chosen*.
  public static func chosen(_ chosen: Int, of dives: Int) -> String {
    "\(chosen) of \(NumberText.count(dives, "dive")) chosen"
  }

  /// *About 9 minutes to download*.
  public static func chosenTakes(_ seconds: TimeInterval) -> String {
    let text = about(seconds)
    return text.prefix(1).uppercased() + text.dropFirst() + " to download"
  }

  /// *Download 3 dives*: the list's confirmation.
  public static func downloadChosen(_ dives: Int) -> String {
    dives == 0 ? "Download" : "Download \(NumberText.count(dives, "dive"))"
  }

  /// The outcome where the logbook holds every dive the computer lists, each with the computer's
  /// original download or sent for it before.
  public static let allInLogbook = "Every dive on this computer is already in your logbook."
  /// The outcome of *Only future dives*.
  public static let onlyFutureChosen = "Only dives made from now on will be downloaded."

  // MARK: - Forgetting

  public static let forget = "Forget this dive computer"
  /// What forgetting `record` means for its next download.
  public static func forgetMessage(_ record: DiveComputerRecord) -> String {
    record.family.listsBeforeReading
      ? "Its next download, on any server, asks which of its dives to download."
      : "Its next download, on any server, takes all of its dives."
  }

  /// *Forget Perdix 3?*
  public static func forgetTitle(_ record: DiveComputerRecord) -> String {
    "Forget \(record.product)?"
  }

  // MARK: - A computer's page

  public static let serialLabel = "Serial number"
  public static let hardwareLabel = "Hardware version"
  public static let firmwareLabel = "Firmware version"
  public static let lastDownloadedLabel = "Last downloaded"

  // MARK: - Waiting

  /// Asked before a download waiting to be imported is removed from the phone: `record` is its
  /// computer's record id.
  public static func removeDownloadWarning(record: String?) -> String {
    guard let record, DiveComputerRecord.family(of: record).listsBeforeReading else {
      return "These dives have not been imported. The next download takes them again only with"
        + " Download all dives."
    }
    return "These dives have not been imported. The next download takes them again only if you"
      + " choose them with Choose dives to download."
  }

  /// *3 dives waiting to upload*.
  public static func waitingToUpload(_ dives: Int) -> String {
    "\(NumberText.count(dives, "dive")) waiting to upload"
  }

  /// *3 dives from Shearwater Perdix 3*: a download's row on *Sync*.
  public static func fromComputer(_ dives: Int, _ computer: String) -> String {
    "\(NumberText.count(dives, "dive")) from \(computer)"
  }

  /// A download's stage on *Sync* while it waits to go up.
  public static let waitingToUploadStage = "Waiting to upload"

  /// Beneath a download that waits, what its last upload met, as a queued write's row says it:
  /// *Last try: the server answered 503*. `nil` is a failure that is not the API's.
  public static func lastTry(_ error: APIError?) -> String {
    switch error {
    case .http(let status, _)?: OutboxAnswer.status(status).sentence
    case .unreachable?: OutboxAnswer.unreachable.sentence
    case let error?: "Last try: \(error.message)"
    case nil: "Last try: the upload failed on this phone"
    }
  }

  /// A download kept because the server answered with an import to review.
  public static let needsNewerServer =
    "The app needs a server released after v0.7.0, one that applies an import in one request."

  /// *Choose a time zone to import 3 dives*.
  public static func chooseTimeZone(_ dives: Int) -> String {
    "Choose a time zone to import \(NumberText.count(dives, "dive"))"
  }

  // MARK: - Downloading

  /// *Downloading dive 3*.
  public static func downloading(_ dive: Int) -> String { "Downloading dive \(dive)" }

  /// *Downloading 2 of 3 new dives*, or without `new` *Downloading 2 of 41 dives*.
  public static func downloading(_ dive: Int, of total: Int, new: Bool = true) -> String {
    "Downloading \(dive) of \(total) " + (new ? "new " : "") + (total == 1 ? "dive" : "dives")
  }

  /// While a download has dives to come and nothing yet to reckon their time by.
  public static let estimatingTimeLeft = "Estimating time left…"

  /// *About 4 minutes left*, *About 1 hour 10 minutes left*, *Less than a minute left*.
  public static func timeLeft(_ seconds: TimeInterval) -> String {
    let text = about(seconds)
    return text.prefix(1).uppercased() + text.dropFirst() + " left"
  }

  /// *about 4 minutes*, *about 1 hour 10 minutes*, *less than a minute*.
  static func about(_ seconds: TimeInterval) -> String {
    guard seconds >= 60 else { return "less than a minute" }
    let minutes = Int((seconds / 60).rounded())
    guard minutes >= 60 else { return "about \(NumberText.count(minutes, "minute"))" }
    let rest = minutes % 60
    return "about \(NumberText.count(minutes / 60, "hour"))"
      + (rest == 0 ? "" : " \(NumberText.count(rest, "minute"))")
  }

  /// *No new dives since 12 October.*
  public static func nothingNew(since: Date, in zone: TimeZone = .current) -> String {
    "No new dives since \(day(since, in: zone))."
  }

  /// *11 dives on this computer*: the count, where the download sets no fingerprint.
  public static func onComputer(_ dives: Int) -> String {
    "\(NumberText.count(dives, "dive")) on this computer"
  }

  /// *3 new dives out of 11 on this computer*: the count, where the download took up from a
  /// fingerprint.
  public static func newOnComputer(_ new: Int, of dives: Int) -> String {
    NumberText.count(new, "new dive") + " out of \(dives) on this computer"
  }

  /// *41 dives to download out of 55 on this computer*: the count, where the download takes dives
  /// the logbook holds.
  public static func toDownloadOnComputer(_ taken: Int, of dives: Int) -> String {
    "\(NumberText.count(taken, "dive")) to download out of \(dives) on this computer"
  }

  /// While the computer says it is busy with another app, which the phone cannot see, before any
  /// dive has downloaded.
  public static let busy = "This computer is busy. The download starts when it is free."

  /// While the computer says it is busy, once a dive has downloaded.
  public static let busyContinues =
    "This computer is busy. The download continues when it is free."

  /// Once another app's handshake broke a transfer, until a dive arrives: the computer never says
  /// it is free of such an app, so the line names what frees it instead.
  public static let busyOtherApp =
    "This computer is busy. Closing other apps that use it lets the download go on."

  /// While a walk waits for a computer that dropped the link, connecting or downloading.
  public static let linkLost =
    "The connection to this computer was lost. The download continues when it is back in range"
    + " with its Bluetooth on."

  /// *3 dives waiting to upload.*: every new dive was downloaded before and waits on the phone
  /// to be imported.
  public static func alreadyWaiting(_ dives: Int) -> String {
    waitingToUpload(dives) + "."
  }

  /// *1 dive could not be downloaded.*: entries whose download failed the same way each time.
  public static func couldNotDownload(_ dives: Int) -> String {
    "\(NumberText.count(dives, "dive")) could not be downloaded."
  }

  /// A found or remembered computer's line beneath its name:
  /// *Serial D9772626 · Last downloaded 12 October*.
  public static func subtitle(serial: String?, lastDownloaded: Date?, in zone: TimeZone = .current)
    -> String?
  {
    var parts: [String] = []
    if let serial { parts.append("Serial \(serial)") }
    if let lastDownloaded { parts.append("Last downloaded \(day(lastDownloaded, in: zone))") }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// *3 dives downloaded.*, with the dives the parser could not read after it.
  public static func downloaded(_ dives: Int, refused: Int) -> String {
    var text = "\(NumberText.count(dives, "dive")) downloaded."
    if refused > 0 { text += " " + couldNotRead(refused) }
    return text
  }

  /// *1 dive could not be read.*
  public static func couldNotRead(_ refused: Int) -> String {
    NumberText.count(refused, "dive") + " could not be read."
  }

  /// A download that stopped on a failure, naming libdivecomputer's status.
  public static func failed(_ status: String) -> String {
    "The download stopped: \(status)."
  }

  public static let cancelled = "The download was cancelled."
  /// A connection that never opened. A computer forgotten in the Settings app keeps its side of
  /// the pairing until it is paired anew from the computer, and until then answers no connection.
  public static let unreachable =
    "The dive computer did not answer. Wake it and turn on its Bluetooth, then connect again."
    + " If you forgot it in the Settings app's Bluetooth list, start a new pairing from the dive"
    + " computer's own Bluetooth menu first."

  /// The archive could not be written on this phone.
  public static func notWritten(_ error: any Error) -> String {
    "The dives could not be kept on this phone. \(error.localizedDescription)"
  }

  // MARK: - Pieces

  /// *Shearwater Perdix 3*.
  public static func title(vendor: String, product: String) -> String {
    let vendor = vendor.trimmingCharacters(in: .whitespaces)
    let product = product.trimmingCharacters(in: .whitespaces)
    return vendor.isEmpty ? product : vendor + " " + product
  }

  static let months = [
    "January", "February", "March", "April", "May", "June", "July", "August", "September",
    "October", "November", "December",
  ]

  /// *25 October*: the day, in `zone`.
  static func day(_ instant: Date, in zone: TimeZone) -> String {
    let clock = DiveComputerArchive.clock(instant, in: zone)
    return "\(clock.date.day) \(months[clock.date.month - 1])"
  }

}
