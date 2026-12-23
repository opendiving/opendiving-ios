import Foundation

/// A list's items under the letter their names start with, in the list's order.
public struct LetterSection<Item>: Identifiable {
  public let letter: String
  public let items: [Item]

  public var id: String { letter }
}

extension LetterSection: Sendable where Item: Sendable {}

/// A list grouped by its names' first letters and the index at its edge that jumps between them,
/// as a phone's contacts.
public enum LetterIndex {
  /// Where a name that starts with no letter goes.
  public static let other = "#"

  /// The letter a name files under: its first letter without its accent, in capitals, or
  /// `other`.
  public static func letter(of name: String) -> String {
    guard let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first, first.isLetter
    else { return other }
    let folded = String(first).folding(options: .diacriticInsensitive, locale: nil).uppercased()
    return folded.first.map(String.init) ?? other
  }

  /// The items under their letters, the letters in order and `other` last, each letter's items in
  /// the list's order. The list's sort need not agree with the letters: a server that puts an
  /// accented name after *Z* still finds it under its letter here.
  public static func sections<Item>(_ items: [Item], name: (Item) -> String)
    -> [LetterSection<Item>]
  {
    let grouped = Dictionary(grouping: items) { letter(of: name($0)) }
    let letters = grouped.keys.filter { $0 != other }.sorted() + [other]
    return letters.compactMap { letter in
      grouped[letter].map { LetterSection(letter: letter, items: $0) }
    }
  }

  /// The letter a touch at `offset` down an index of `height` points falls on, the letters
  /// sharing it evenly; one beyond either end takes the nearest letter.
  public static func letter(at offset: Double, height: Double, letters: [String]) -> String? {
    guard !letters.isEmpty, height > 0 else { return letters.first }
    let position = Int((offset / height * Double(letters.count)).rounded(.down))
    return letters[min(max(position, 0), letters.count - 1)]
  }
}
