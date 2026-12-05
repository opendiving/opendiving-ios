import SwiftUI

/// Makes `change` with every animation it would start turned off, for a presentation that animates
/// what moves itself.
func withoutAnimation(_ change: () -> Void) {
  var transaction = Transaction()
  transaction.disablesAnimations = true
  withTransaction(transaction, change)
}
