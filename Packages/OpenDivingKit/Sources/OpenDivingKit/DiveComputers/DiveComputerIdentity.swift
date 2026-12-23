/// One dive computer as the device reported itself, with its serial spelled as its family's
/// exports spell it (``DiveComputerFamily/serial(deviceInfo:)``,
/// ``DiveComputerFamily/serial(advertisedIn:)``).
public struct DiveComputerIdentity: Codable, Hashable, Sendable {
  public let family: DiveComputerFamily
  /// libdivecomputer's descriptor vendor, `Shearwater`.
  public let vendor: String
  /// libdivecomputer's descriptor product, `Perdix 3`.
  public let product: String
  public let serial: String
  public let firmware: String?
  /// As the computer names its hardware, for a family whose walk reads it: a Shearwater's id in
  /// hex, a Nautic's `Seal_RevA3`.
  public let hardware: String?
  /// libdivecomputer's `dc_family_t` and model numbers at the pinned library: what the open
  /// used. The model number is the descriptor's third part, which a stored original's tag
  /// carries beside the vendor and product; the family number is numbered per build, so it is
  /// never written anywhere or kept.
  public let familyNumber: UInt32
  public let modelNumber: UInt32

  public init(
    family: DiveComputerFamily, vendor: String, product: String, serial: String,
    firmware: String?, hardware: String? = nil, familyNumber: UInt32, modelNumber: UInt32
  ) {
    self.family = family
    self.vendor = vendor
    self.product = product
    self.serial = serial
    self.firmware = firmware
    self.hardware = hardware
    self.familyNumber = familyNumber
    self.modelNumber = modelNumber
  }

  /// *Shearwater Perdix 3*: what the screens call the computer.
  public var title: String { DiveComputerText.title(vendor: vendor, product: product) }

  /// The ``DiveComputerRecord/id`` its record goes by.
  var recordID: String { DiveComputerRecord.name(family: family, serial: serial) }
}
