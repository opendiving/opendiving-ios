import OpenDivingKit
import PDFKit
import SwiftUI
import UIKit

/// The check-in sheet a dive centre reads at a counter, as *Dive Center Check-in* and the
/// signed-out sheet draw it, inside the host's scroll view: or, with none on the phone, why not.
struct CheckinSheetView: View {
  let model: CheckinSheetModel
  /// Its host's, so the decoded sides outlast the sheet leaving the screen.
  let pictures: PictureCache
  @State private var fullScreen: FullScreenCard?
  @State private var aboutHeight: CGFloat = 0
  @Environment(Session.self) private var session
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Group {
      if let content = model.content {
        sheet(content)
      } else if model.isRefreshing {
        EmptyOrErrorView(status: .loading)
      } else if let error = model.refreshError {
        EmptyOrErrorView(status: .failed(message: error)) {
          Task { await model.refresh() }
        }
      } else {
        EmptyOrErrorView(
          status: .empty(
            icon: .idCard, title: "No check-in sheet on this phone",
            message: model.isSignedIn
              ? nil : "Sign in once with a connection and the sheet is kept here."))
      }
    }
    .fullScreenCover(item: $fullScreen) { card in
      FullScreenCardView(card: card)
    }
  }

  private func sheet(_ content: CheckinSheetContent) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      // In line with the cards' text, as the section titles stand, rather than their edge.
      Group {
        if model.lastUpdated != nil || model.refreshError != nil || !model.isSignedIn {
          status
        }
        header(content)
      }
      .cardTextInset()
      section("Diving") {
        facts(content.diving)
      }
      if !content.insurance.isEmpty {
        section("Dive Insurance") {
          ForEach(Array(content.insurance.enumerated()), id: \.offset) { _, policy in
            facts(policy)
          }
        }
      }
      if !content.emergencyContacts.isEmpty {
        section("Emergency Contacts") {
          ForEach(Array(content.emergencyContacts.enumerated()), id: \.offset) { _, contact in
            facts(contact)
          }
        }
      }
      if !content.cards.isEmpty {
        section("Certifications") {
          ForEach(content.cards) { card in
            certification(card)
          }
        }
      }
    }
  }

  /// A section's title over its cards, a policy, a contact or a certification to each.
  private func section(_ title: String, @ViewBuilder cards: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      SectionTitle(title: title)
      VStack(spacing: 12) {
        cards()
      }
    }
  }

  private func facts(_ figures: [Figure]) -> some View {
    ListCard {
      ForEach(figures, id: \.label) { figure in
        FactRow(label: figure.label, value: figure.value ?? "")
      }
    }
  }

  /// When the sheet was read, as every list says it, why the last refresh failed, and the way to
  /// refresh signed out.
  private var status: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let lastUpdated = model.lastUpdated {
        LastUpdatedLine(date: lastUpdated)
      }
      if let error = model.refreshError {
        Text(error)
          .font(.footnote)
          .foregroundStyle(Color.danger)
      }
      if !model.isSignedIn {
        Button("Sign in to refresh") { dismiss() }
          .font(.footnote)
          .accentRow()
      }
    }
  }

  /// The portrait, or its placeholder, as tall as the name and the details beside it, within
  /// bounds.
  private func header(_ content: CheckinSheetContent) -> some View {
    let height = min(max(aboutHeight, Self.minPortraitHeight), Self.maxPortraitHeight)
    return HStack(alignment: .top, spacing: 16) {
      CheckinPortrait(
        content: content, model: model, pictures: pictures, height: height, session: session)
      VStack(alignment: .leading, spacing: 8) {
        Text(content.name)
          .font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        details(content.about)
      }
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        aboutHeight = $0
      }
    }
  }

  // Below this, beside a name with no details, a face is too small to tell; past this, at the
  // accessibility text sizes, the portrait would crowd the name off the row.
  private static let minPortraitHeight: CGFloat = 72
  private static let maxPortraitHeight: CGFloat = 160

  /// Each detail's value after its symbol, the label left to VoiceOver.
  private func details(_ facts: [Fact]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(facts, id: \.self) { fact in
        if let text = fact.text, let icon = fact.icon {
          Label {
            Text(text)
              .textSelection(.enabled)
          } icon: {
            Image(icon)
              .foregroundStyle(.secondary)
          }
          .font(.subheadline)
          .accessibilityElement(children: .combine)
          .accessibilityLabel(fact.accessibilityLabel.map { "\($0): \(text)" } ?? text)
        }
      }
    }
  }

  /// The card's name, its agency at the row's end, and its stored pictures as its first row,
  /// then its details as the facts' rows.
  private func certification(_ card: CheckinCardContent) -> some View {
    ListCard {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(card.name)
            .font(.headline)
          if let expiry = card.expiry {
            BadgeView(expiry.label, style: expiry == .expired ? .destructive : .coral)
          }
          Spacer(minLength: 0)
          if let agency = card.agency {
            BadgeView(agency, style: .outline)
          }
        }
        ForEach(card.sides) { side in
          if let image = pictures.image(side.file, from: model) {
            sideView(side, image: image, of: card)
          }
        }
      }
      ForEach(card.rows, id: \.label) { figure in
        FactRow(label: figure.label, value: figure.value ?? "")
      }
      if let notes = card.notes {
        FactRow(label: "Notes", value: notes, isWide: true)
      }
    }
  }

  private func sideView(
    _ side: CheckinCardContent.Side, image: UIImage, of card: CheckinCardContent
  ) -> some View {
    Button {
      fullScreen = FullScreenCard(card: card, startingAt: side, pictures: pictures, model: model)
    } label: {
      CertificationCardFrame {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(side.label) of \(card.name)")
    .accessibilityHint("Shows the card full-screen")
  }
}

/// The diver's portrait, or its placeholder, `height` tall. Signed in, a tap opens the portrait's
/// menu, as *Account*'s picture opens the profile picture's, and the sheet is read again once the
/// server has the change.
private struct CheckinPortrait: View {
  let content: CheckinSheetContent
  let model: CheckinSheetModel
  let pictures: PictureCache
  let height: CGFloat

  @State private var editor: PictureFieldModel
  @State private var picker = PicturePicker(kind: .portrait)
  @State private var rereading = false

  init(
    content: CheckinSheetContent, model: CheckinSheetModel, pictures: PictureCache,
    height: CGFloat, session: Session
  ) {
    self.content = content
    self.model = model
    self.pictures = pictures
    self.height = height
    _editor = State(initialValue: PictureFieldModel(kind: .portrait, session: session))
  }

  private let shape = RoundedRectangle(cornerRadius: 8)

  private var busy: Bool { picker.isBusy(with: editor) || rereading }

  var body: some View {
    if model.isSignedIn {
      picture
        .accessibilityHidden(true)
        .sendingPicture(busy, in: shape)
        .pictureMenu(
          editor, picker: picker,
          accessibilityLabel: editor.hasPicture ? "Edit portrait" : "Add portrait",
          menuTop: height,
          save: .atOnce {
            rereading = true
            await model.refresh()
            // Reads the new version from the sheet just cached, which ends the edit's stand-in.
            await editor.loadStored()
            rereading = false
          })
    } else {
      picture
        .clipShape(shape)
    }
  }

  private var picture: some View {
    Group {
      if let portrait = content.portrait, let image = pictures.image(portrait, from: model) {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
          .accessibilityLabel("Portrait of \(content.name)")
      } else {
        PortraitPlaceholder(showsSymbol: !busy)
          .accessibilityElement()
          .accessibilityLabel("No portrait")
      }
    }
    .frame(width: height * CGFloat(PictureKind.portrait.aspect), height: height)
  }
}

/// Pictures decoded once from the cached bytes: an image, or a PDF's first page drawn at the
/// card's aspect.
@MainActor
final class PictureCache {
  private var images: [CheckinSheetFile: UIImage] = [:]

  func image(_ file: CheckinSheetFile, from model: CheckinSheetModel) -> UIImage? {
    if let image = images[file] { return image }
    guard let data = model.data(for: file) else { return nil }
    let image = file.isPDF ? Self.firstPage(of: data) : UIImage(data: data)
    images[file] = image
    return image
  }

  private static func firstPage(of data: Data) -> UIImage? {
    guard let page = PDFDocument(data: data)?.page(at: 0) else { return nil }
    let width: CGFloat = 2026
    return page.thumbnail(
      of: CGSize(width: width, height: width / CertificationCardCrop.aspect), for: .mediaBox)
  }
}

/// One card's stored sides, full-screen, the tapped one first in view.
private struct FullScreenCard: Identifiable {
  struct Page: Identifiable {
    let id: String
    let label: String
    let image: UIImage
  }

  let id = UUID()
  let title: String
  let pages: [Page]
  let start: String

  @MainActor
  init(
    card: CheckinCardContent, startingAt side: CheckinCardContent.Side, pictures: PictureCache,
    model: CheckinSheetModel
  ) {
    title = card.name
    pages = card.sides.compactMap { side in
      pictures.image(side.file, from: model).map {
        Page(id: side.id, label: side.label, image: $0)
      }
    }
    start = side.id
  }
}

/// A card side filling the screen, rotating with the phone, front and back by swipe, with
/// the screen at full brightness while it is up.
private struct FullScreenCardView: View {
  let card: FullScreenCard
  @State private var selection: String
  @State private var brightness = CardBrightness(screen: WindowSceneBrightness())
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase

  init(card: FullScreenCard) {
    self.card = card
    _selection = State(initialValue: card.start)
  }

  var body: some View {
    NavigationStack {
      TabView(selection: $selection) {
        ForEach(card.pages) { page in
          Image(uiImage: page.image)
            .resizable()
            .scaledToFit()
            .padding()
            .accessibilityLabel("\(page.label) of \(card.title)")
            .tag(page.id)
        }
      }
      .tabViewStyle(.page(indexDisplayMode: card.pages.count > 1 ? .always : .never))
      .background(Color.black)
      .navigationTitle(card.pages.first { $0.id == selection }?.label ?? card.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(.black, for: .navigationBar)
      .toolbarColorScheme(.dark, for: .navigationBar)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .onAppear { brightness.cardShown() }
    .onDisappear { brightness.cardDismissed() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        brightness.appBecameActive()
      } else {
        brightness.appResignedActive()
      }
    }
  }
}

#Preview {
  let session = Session.signedOutStub(transport: StubTransport(routes: [:]))
  ScrollView {
    CheckinSheetView(model: CheckinSheetModel(session: session), pictures: PictureCache())
      .padding()
  }
  .environment(session)
}
