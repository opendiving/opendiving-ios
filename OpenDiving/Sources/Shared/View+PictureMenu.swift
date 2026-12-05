import OpenDivingKit
import SwiftUI

extension View {
  /// Opens, on a tap anywhere on the view, the menu of one of the account's pictures: take a photo,
  /// choose one, *Use profile picture* for the portrait and, once there is a picture, adjust its
  /// crop or delete it. Each is sent as soon as it is chosen and `saved` runs once the server has
  /// it; a refusal puts the stored picture back and says why. The menu grows out of the view's
  /// foot, from `menuTop` down.
  func pictureMenu(
    _ model: PictureFieldModel, picker: PicturePicker, accessibilityLabel: String,
    menuTop: CGFloat, saved: @escaping () async -> Void = {}
  ) -> some View {
    modifier(
      PictureMenu(
        model: model, picker: picker, accessibilityLabel: accessibilityLabel, menuTop: menuTop,
        saved: saved))
  }
}

private struct PictureMenu: ViewModifier {
  let model: PictureFieldModel
  let picker: PicturePicker
  let accessibilityLabel: String
  let menuTop: CGFloat
  let saved: () async -> Void

  @State private var confirmingDelete = false
  @State private var failure: String?

  func body(content: Content) -> some View {
    content
      .overlay {
        AnchoredMenuButton(
          items: items, accessibilityLabel: accessibilityLabel, menuTop: menuTop
        )
        .disabled(picker.isBusy(with: model))
        .needsServer()
      }
      .picturePicker(picker, confirm: PictureKind.cropSave) { save($0) }
      .confirmationDialog(
        "Delete your \(model.kind.label)?", isPresented: $confirmingDelete,
        titleVisibility: .visible
      ) {
        Button("Delete", role: .destructive) { save(.remove) }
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
    if model.hasPicture, model.canAdjust {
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
    if model.hasPicture {
      items.append(
        .init(title: "Delete", systemImage: "trash", destructive: true) { confirmingDelete = true })
    }
    return items
  }

  private func save(_ edit: PictureEdit) {
    Task {
      failure = await model.save(edit)
      if failure == nil { await saved() }
    }
  }
}
