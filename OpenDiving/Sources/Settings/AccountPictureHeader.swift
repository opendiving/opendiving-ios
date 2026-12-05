import OpenDivingKit
import SwiftUI

/// *Account*'s head: the profile picture, centred, over *Edit photo* — *Add photo* while there is
/// none — the whole head opening the menu that takes a photo, chooses one and, once there is a picture,
/// adjusts its crop or deletes it. Each is sent as soon as it is chosen; a refusal puts the
/// stored picture back and says why.
struct AccountPictureHeader: View {
  let model: PictureFieldModel

  @State private var picker = PicturePicker(kind: .avatar)

  private static let side: CGFloat = 144
  private static let spacing: CGFloat = 10

  var body: some View {
    VStack(spacing: Self.spacing) {
      picture
      Text(model.hasPicture ? "Edit photo" : "Add photo")
        .bold()
        .accentRow()
    }
    .accessibilityHidden(true)
    // The menu opens from the label, below the picture, wherever on the head the tap lands.
    .pictureMenu(
      model, picker: picker, accessibilityLabel: model.hasPicture ? "Edit photo" : "Add photo",
      menuTop: Self.side + Self.spacing
    )
    .frame(maxWidth: .infinity)
  }

  private var picture: some View {
    PicturePreview(model: model, width: Self.side, showsPending: false)
      .sendingPicture(picker.isBusy(with: model), in: Circle())
      // In the name's colour, as on the diver's own page.
      .overlay { Circle().strokeBorder(Color.primary, lineWidth: 1) }
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  List {
    AccountPictureHeader(model: PictureFieldModel(kind: .avatar, session: session))
      .listRowBackground(Color.clear)
  }
  .environment(session)
}
