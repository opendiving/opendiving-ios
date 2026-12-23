/// What kind of servicing a schedule or a service is about, in the API's order, which is the
/// pickers' (`SERVICE_KINDS`), and how each reads.
public enum GearServiceKinds {
  public static let all = [
    "service", "visual_inspection", "hydrostatic_test", "battery", "oxygen_clean", "other",
  ]

  static let labels = [
    "service": "Service",
    "visual_inspection": "Visual inspection",
    "hydrostatic_test": "Hydrostatic test",
    "battery": "Battery",
    "oxygen_clean": "Oxygen cleaning",
    "other": "Other",
  ]

  /// *Visual inspection*; a key this build does not know, de-snaked (`serviceKindLabel`).
  public static func label(_ kind: String) -> String {
    VocabularyLabels.labelOrFallback(labels, kind)
  }

  /// The picker's keys: the vocabulary, and `current` after it where the API sent one this
  /// build does not know, so the form still shows what the record holds.
  public static func options(including current: String) -> [String] {
    FormVocabulary.offered(all, including: current)
  }
}
