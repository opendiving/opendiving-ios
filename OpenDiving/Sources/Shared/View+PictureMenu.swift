import OpenDivingKit
import SwiftUI

/// When a picture menu's choice reaches the server.
enum PictureMenuSave {
  /// As it is chosen; `saved` runs once the server has it.
  case atOnce(saved: () async -> Void = {})
  /// With the form's own save, which sends the edit the menu leaves on the model.
  case withForm

  var isWithForm: Bool {
    if case .withForm = self { return true }
    return false
  }
}

extension View {
  /// Opens, on a tap anywhere on the view, the menu of one of the account's pictures: take a photo,
  /// choose one, *Use profile picture* for the portrait and, once there is a picture, adjust its
  /// crop or delete it. Sent `atOnce`, a refusal puts the stored picture back and says why. The
  /// menu grows out of the view's foot, from `menuTop` down.
  func pictureMenu(
    _ model: PictureFieldModel, picker: PicturePicker, accessibilityLabel: String,
    menuTop: CGFloat, save: PictureMenuSave = .atOnce()
  ) -> some View {
    modifier(
      PictureMenu(
        model: model, picker: picker, accessibilityLabel: accessibilityLabel, menuTop: menuTop,
        save: save))
  }
}

private struct PictureMenu: ViewModifier {
  let model: PictureFieldModel
  let picker: PicturePicker
  let accessibilityLabel: String
  let menuTop: CGFloat
  let save: PictureMenuSave

  @State private var confirmingDelete = false
  @State private var failure: String?

  private var withForm: Bool { save.isWithForm }

  func body(content: Content) -> some View {
    content
      .overlay {
        AnchoredMenuButton(
          items: items, accessibilityLabel: accessibilityLabel, menuTop: menuTop
        )
        .disabled(picker.isBusy(with: model))
        .needsServer()
      }
      .picturePicker(picker, confirm: withForm ? PictureKind.cropConfirm : PictureKind.cropSave) {
        choose($0)
      }
      .confirmationDialog(
        "Delete your \(model.kind.label)?", isPresented: $confirmingDelete,
        titleVisibility: .visible
      ) {
        Button("Delete", role: .destructive) { choose(.remove) }
      }
      .alert(
        "Error", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(failure ?? "")
      }
  }

  private var items: [AnchoredMenuButton.Item] {
    var items: [AnchoredMenuButton.Item] = []
    if CameraPicker.isAvailable {
      items.append(.init(title: "Take photo", systemImage: "camera") { picker.takingPhoto = true })
    }
    items.append(
      .init(title: "Choose photo", systemImage: "photo.on.rectangle") {
        picker.choosingPhoto = true
      })
    if model.canAdjust {
      items.append(
        .init(title: "Adjust", systemImage: "crop") {
          Task { await picker.open(.adjust, on: model) }
        })
    }
    if model.canCopy {
      items.append(
        .init(title: "Use profile picture", systemImage: "person.crop.circle") {
          Task { await picker.open(.copy, on: model) }
        })
    }
    if withForm {
      // Nothing is lost until the form saves, so a removal asks nothing and can be taken back.
      if let bin = model.bin {
        items.append(
          .init(
            title: bin.title, systemImage: bin == .remove ? "trash" : "arrow.uturn.backward",
            destructive: bin == .remove
          ) { model.pressBin() })
      }
    } else if model.hasPicture {
      items.append(
        .init(title: "Delete", systemImage: "trash", destructive: true) { confirmingDelete = true })
    }
    return items
  }

  private func choose(_ edit: PictureEdit) {
    switch save {
    case .withForm:
      model.set(edit)
    case .atOnce(let saved):
      Task {
        failure = await model.save(edit)
        if failure == nil { await saved() }
      }
    }
  }
}
