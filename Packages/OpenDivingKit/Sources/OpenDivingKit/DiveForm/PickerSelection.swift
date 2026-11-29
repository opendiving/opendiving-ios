import Foundation

/// The rows a picker that adds several has marked, in the order they were tapped: a tap marks a
/// row and a second unmarks it, and the sheet's + becomes `addLabel` once one is marked. The rows
/// are kept whole, so a server match marked before the search moved on is still added by name.
public struct PickerSelection: Hashable, Sendable {
  public private(set) var rows: [FormPickerRow] = []

  public init() {}

  public var isEmpty: Bool { rows.isEmpty }

  public func contains(_ ref: RecordRef) -> Bool {
    rows.contains { $0.ref == ref }
  }

  public mutating func toggle(_ row: FormPickerRow) {
    if let index = rows.firstIndex(where: { $0.ref == row.ref }) {
      rows.remove(at: index)
    } else {
      rows.append(row)
    }
  }

  /// What the sheet's + says while something is marked.
  public var addLabel: String { "Add \(rows.count)" }
}
