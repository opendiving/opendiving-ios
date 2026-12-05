import OpenDivingKit
import SwiftUI

/// A picture as a screen's head, as *Account* has the profile picture: centred, over *Edit photo*
/// — *Add photo* while there is none — the whole head opening the menu that takes a photo,
/// chooses one and, once there is a picture, adjusts its crop or deletes it. Saved `withForm`, the
/// head draws the pending change and says under it what the save will do.
struct PictureHeader: View {
  let model: PictureFieldModel
  let save: PictureMenuSave

  @State private var picker: PicturePicker

  init(model: PictureFieldModel, save: PictureMenuSave = .atOnce()) {
    self.model = model
    self.save = save
    _picker = State(initialValue: PicturePicker(kind: model.kind))
  }

  private static let height: CGFloat = 144
  private static let spacing: CGFloat = 10

  private var withForm: Bool { save.isWithForm }

  private var shape: AnyShape {
    model.kind == .avatar ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8))
  }

  var body: some View {
    VStack(spacing: Self.spacing) {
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
        menuTop: Self.height + Self.spacing, save: save
      )
      if withForm, let caption = model.caption {
        Text(caption)
          .font(.caption)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
  }

  private var picture: some View {
    PicturePreview(
      model: model, width: Self.height * CGFloat(model.kind.aspect), showsPending: withForm
    )
    .sendingPicture(picker.isBusy(with: model), in: shape)
    // In the name's colour, as on the diver's own page.
    .overlay {
      if model.kind == .avatar { Circle().strokeBorder(Color.primary, lineWidth: 1) }
    }
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  List {
    PictureHeader(model: PictureFieldModel(kind: .avatar, session: session))
      .listRowBackground(Color.clear)
    PictureHeader(model: PictureFieldModel(kind: .portrait, session: session), save: .withForm)
      .listRowBackground(Color.clear)
  }
  .environment(session)
}
