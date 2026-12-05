import OpenDivingKit
import SwiftUI

extension PictureKind {
  /// The picture's outline wherever it is drawn: the avatar round, the portrait a photo's corners.
  var shape: AnyShape {
    self == .avatar ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8))
  }
}
