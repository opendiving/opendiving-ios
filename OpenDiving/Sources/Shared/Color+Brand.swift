import SwiftUI

extension Color {
  /// The web's `--teal`, the CSS named colour #008080, the same in light and dark. The system's
  /// `.teal` is a lighter colour that changes with the appearance. This is the fill, under white
  /// text and in a switch.
  static let brandTeal = Color(red: 0, green: 128 / 255, blue: 128 / 255)

  /// The web's `--coral`, the CSS named colour #FF7F50, the same in light and dark.
  static let brandCoral = Color(red: 1, green: 127 / 255, blue: 80 / 255)

  /// The sun's yellow, a warm amber that sits between the coral and the teal: deeper in the light,
  /// where a lighter one is lost on pale glass.
  static let sun = Color(
    UIColor {
      $0.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 194 / 255, blue: 51 / 255, alpha: 1)
        : UIColor(red: 229 / 255, green: 158 / 255, blue: 0, alpha: 1)
    })

  /// The asset catalog's `AccentColor` as a colour: #008080 in the light and a lighter teal in the
  /// dark, where #008080 is too dim to read.
  static let accentText = Color("AccentColor")

  /// The web's `--destructive`, a dark coral in the light and a light one in the dark, for text and
  /// symbols. Dialogs, menus and alerts stay the system's red, which nothing can reach.
  static let danger = Color(
    UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 0.467, blue: 0.36, alpha: 1)
        : UIColor(red: 0.79, green: 0.174, blue: 0.05, alpha: 1)
    })

  /// The web's `--destructive-solid`, the fill under white text in both appearances.
  static let dangerFill = Color(red: 0.752, green: 0.165, blue: 0.048)

  /// The label on a disabled filled button: a step lighter than the system's grey fill in the
  /// light and a step darker in the dark, so it reads as the button's own text, put away.
  static let disabledOnFill = Color(
    UIColor {
      $0.userInterfaceStyle == .dark
        ? UIColor(white: 12 / 255, alpha: 1)
        : UIColor(white: 248 / 255, alpha: 1)
    })

  /// A page that opens with a map head: the colour the head's map fades into, so the two meet
  /// without a seam.
  static let pageBackground = Color(.systemBackground)

  /// ``pageBackground`` as a page has it, for a sheet that should read as one: a sheet's raised
  /// level turns the system's background grey in the dark.
  static let basePageBackground = Color(
    UIColor {
      UIColor.systemBackground.resolvedColor(
        with: $0.modifyingTraits { $0.userInterfaceLevel = .base })
    })

  /// The site finder's panel, and what stands pinned in it over what scrolls.
  static let panelFill = Color(.systemGroupedBackground)

  /// A ticked row in a list to pick from: a step lighter than the system's selected grey in the
  /// light, the system's own in the dark.
  static let pickedRow = Color(
    UIColor {
      $0.userInterfaceStyle == .dark ? .systemGray4 : .systemGray5
    })

  /// A card on such a page, set off from it in both appearances.
  static let cardFill = Color(.secondarySystemBackground)

  /// The map's open water, in the colour the web names its sea: under a map, where it has no tile
  /// to draw — past the world's edge, or before the tiles arrive — and in place of one.
  static let mapWater = Color(
    UIColor {
      $0.userInterfaceStyle == .dark
        ? UIColor(red: 68 / 255, green: 108 / 255, blue: 107 / 255, alpha: 1)
        : UIColor(red: 163 / 255, green: 206 / 255, blue: 205 / 255, alpha: 1)
    })
}
