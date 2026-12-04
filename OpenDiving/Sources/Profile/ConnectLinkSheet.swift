import OpenDivingKit
import SwiftUI
import UIKit

/// The profile's QR button's pane: the diver's connect link as a QR code to show, its share and
/// copy under it and its reset and removal in the top bar's menu, or the way to make one while
/// there is none; and
/// under it a scanner for somebody else's link. A scanned link the app acts on closes the pane,
/// its screen opening as it closes, and one it does not act on is answered here: a connect link
/// on the flagship with the switch there, which closes the pane first.
struct ConnectLinkSheet: View {
  @Environment(Session.self) private var session

  var body: some View {
    ConnectLinkPane(session: session)
  }
}

private struct ConnectLinkPane: View {
  @Environment(Session.self) private var session
  /// The root's; absent only where a test or a preview hosts the pane alone.
  @Environment(ScreenPresenter.self) private var presenter: ScreenPresenter?
  @Environment(SignInFlow.self) private var signIn: SignInFlow?
  @State private var model: ConnectLinkModel
  @State private var isScanning = false
  @State private var scannerUnavailable: ConnectLinkModel.ScannerUnavailable?
  @State private var answer: GivenLinkAnswer?
  /// The screen a given link opens, once the pane has closed.
  @State private var handedOver: AppLink.Screen?
  /// The switch to the flagship a given link's answer was taken up on, once the pane has closed:
  /// the switch starts the signed-in screens over, the pane's among them.
  @State private var switching: FlagshipOffer?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  init(session: Session) {
    _model = State(initialValue: ConnectLinkModel(session: session))
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 16) {
          content
          Divider()
          others
        }
        .frame(maxWidth: .infinity)
        .padding()
      }
      .navigationTitle(ConnectLinkModel.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
        if model.linkAddress != nil {
          ToolbarItem(placement: .topBarTrailing) {
            Menu {
              changeButton(.reset)
              changeButton(.remove)
            } label: {
              Label(ConnectLinkModel.actionsLabel, systemImage: "ellipsis")
            }
            // On the menu rather than its items, which leave with it as it closes.
            .confirmsConnectLinkChange(.reset, model: model)
            .confirmsConnectLinkChange(.remove, model: model)
          }
        }
      }
    }
    .onDisappear {
      if let handedOver { presenter?.open(handedOver) }
      if let switching, let signIn {
        Task {
          if let screen = await signIn.switchToFlagship(switching) { presenter?.open(screen) }
        }
      }
    }
    .task { await model.load() }
    .task { await model.followRoute() }
    // Whether the instance admits only those invited, which the pane's note depends on.
    .task { await session.loadServerInfo() }
  }

  @ViewBuilder private var content: some View {
    // Read again each time the pane opens; a read that fails leaves the phone's copy dated.
    if let lastUpdated = model.lastUpdated {
      LastUpdatedLine(date: lastUpdated)
    }
    if !model.isLinkRead {
      if let failure = model.linkLoadFailure {
        Text(ConnectLinkModel.linkLoadFailed + " " + failure)
          .foregroundStyle(.secondary)
        Button("Try again") { Task { await model.load() } }
          .needsServer()
          .accentRow()
      } else {
        HStack {
          BubbleSpinner()
          Text(ConnectLinkModel.loading)
        }
        .foregroundStyle(.secondary)
      }
    } else if let address = model.linkAddress {
      ConnectQRCode(address: address.absoluteString, label: ConnectLinkModel.qrLabel)
      note(ConnectLinkModel.linkLive)
      if let instance = model.instanceNote {
        note(instance)
      }
      // Each as wide as its label at least, where an `HStack` would halve the row and break the
      // longer one; over each other where both do not fit.
      ViewThatFits(in: .horizontal) {
        EqualPaddingRow(spacing: 12) { handOnButtons(address) }
        VStack(spacing: 12) { handOnButtons(address) }
      }
      .controlSize(.large)
      failure
    } else {
      Text(ConnectLinkModel.linkNone)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
      if let instance = model.instanceNote {
        note(instance)
      }
      Button {
        Task { await model.createLink() }
      } label: {
        Label(ConnectLinkModel.linkCreate, systemImage: "link")
          .frame(maxWidth: .infinity)
      }
      .brandProminentButton()
      .controlSize(.large)
      .disabled(model.isChangingLink)
      .needsServer()
      failure
    }
  }

  /// The scanner, and the answer to what it read.
  @ViewBuilder private var others: some View {
    Text(ConnectLinkModel.othersTitle)
      .font(.headline)
    note(ConnectLinkModel.othersNote)
    if isScanning {
      QRCodeScanner { give($0) }
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityLabel(ConnectLinkModel.scannerLabel)
      Button(ConnectLinkModel.stopScanning) { isScanning = false }
        .accentRow()
    } else {
      Button {
        Task { await startScanning() }
      } label: {
        Label(ConnectLinkModel.scanButton, systemImage: "qrcode.viewfinder")
          .frame(maxWidth: .infinity)
      }
      .brandBorderedButton()
      .controlSize(.large)
    }
    if let scannerUnavailable {
      note(scannerUnavailable.reason)
    }
    if let answer {
      Text(answer.sentence)
        .multilineTextAlignment(.center)
      if case .flagship(let offer) = answer, signIn != nil {
        Button(FlagshipOffer.switchButton) {
          switching = offer
          dismiss()
        }
        .accentRow()
      }
      if let url = answer.browser {
        Button(GivenLinkAnswer.openInBrowser) { openURL(url) }
          .accentRow()
      }
    }
  }

  private func startScanning() async {
    answer = nil
    scannerUnavailable = await QRCodeScanner.unavailable()
    isScanning = scannerUnavailable == nil
  }

  private func give(_ text: String) {
    isScanning = false
    guard let url = AppLink.url(given: text) else {
      answer = .notALink
      return
    }
    switch AppLinkRouter.action(for: url, from: .given, state: session.state) {
    case .open(let screen):
      answer = nil
      handedOver = screen
      dismiss()
    case .answer(let given):
      answer = given
    case .browser(let url):
      openURL(url)
    case .signIn(let token):
      dismiss()
      Task { await signIn?.redeemLink(token) }
    case .hold:
      // Only a link from outside is held.
      answer = .signInFirst
    case .offerFlagship(let offer):
      // Only a link from outside is asked about in an alert.
      answer = .flagship(offer)
    }
  }

  private func note(_ text: String) -> some View {
    Text(text)
      .font(.footnote)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
  }

  @ViewBuilder private var failure: some View {
    if model.isChangingLink {
      BubbleSpinner()
    } else if let failure = model.linkFailure {
      FieldMessage(failure)
    }
  }

  /// *Share* in the sign-in's coral beside *Copy*, bordered as the pane's other buttons.
  @ViewBuilder private func handOnButtons(_ address: URL) -> some View {
    ShareLink(
      item: address, subject: Text(model.shareTitle), preview: SharePreview(model.shareTitle)
    ) {
      Label(ConnectLinkModel.shareButton, systemImage: "square.and.arrow.up")
        .bold()
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.borderedProminent)
    .tint(.brandCoral)
    CopyLinkButton(address: address)
  }

  private func changeButton(_ change: ConnectLinkModel.LinkChange) -> some View {
    let isRemoval = change == .remove
    return Button(
      isRemoval ? ConnectLinkModel.removeButton : ConnectLinkModel.resetButton,
      systemImage: isRemoval ? "trash" : "arrow.counterclockwise",
      role: isRemoval ? .destructive : nil
    ) { model.askToConfirm(change) }
    .disabled(model.isChangingLink)
    .needsServer()
  }
}

/// *Copy*, saying *Link copied* for a moment once it has.
private struct CopyLinkButton: View {
  let address: URL
  @State private var showsCopied = false
  /// Counts copies, so a second keeps *Link copied* up for its own while.
  @State private var copies = 0

  var body: some View {
    Button {
      UIPasteboard.general.string = address.absoluteString
      withAnimation(.easeOut(duration: 0.15)) { showsCopied = true }
      copies += 1
    } label: {
      // Both laid out, so the button keeps the wider's width and *Share* beside it stays still.
      ZStack {
        Label(ConnectLinkModel.copyButton, systemImage: "doc.on.doc")
          .opacity(showsCopied ? 0 : 1)
        Label(ConnectLinkModel.copied, systemImage: "checkmark")
          .opacity(showsCopied ? 1 : 0)
      }
      .frame(maxWidth: .infinity)
    }
    .brandBorderedButton()
    .accessibilityLabel(showsCopied ? ConnectLinkModel.copied : ConnectLinkModel.copyButton)
    .sensoryFeedback(.success, trigger: copies)
    .task(id: copies) {
      guard copies > 0 else { return }
      try? await Task.sleep(for: .seconds(1.5))
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.15)) { showsCopied = false }
    }
  }
}

#Preview {
  Color.clear
    .sheet(isPresented: .constant(true)) { ConnectLinkSheet() }
    .environment(ScreenPresenter())
    .environment(
      Session.stub(
        transport: StubTransport(routes: [
          "GET user/connect-link": .json(
            #"{"token":"9f86d081884c7d659a2feaa0c55ad015","#
              + #""created_at":"2026-11-01T10:00:00Z"}"#)
        ])))
}
