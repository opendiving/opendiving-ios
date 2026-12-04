import OpenDivingKit
import SwiftUI
import UIKit

/// The profile's QR button grown into a pane over the dimmed, softened page: the diver's connect
/// link as a QR code alone, or the way to make one while there is none. It puts its controls in the
/// page's own bars, which trade them for the page's buttons as between two pages: the close in the
/// top-left corner and the share in the top-right, and a bar at the foot holding the scanner for
/// somebody else's link and the menu that copies, resets and removes the link. A tap beside the
/// pane closes it too. The page hides its own buttons while ``ConnectLinkMorph/isOpen``.
///
/// A scanned link the app acts on closes the pane, its screen opening as it closes, and one it does
/// not act on is answered in the pane: a connect link on the flagship with the switch there, which
/// closes the pane first.
struct ConnectLinkPane: View {
  /// Where the QR button is drawn, in the window's space, as the pane opens.
  let buttonFrame: CGRect
  let morph: ConnectLinkMorph
  @Environment(Session.self) private var session

  var body: some View {
    ConnectLinkPaneContent(session: session, buttonFrame: buttonFrame, morph: morph)
  }
}

private struct ConnectLinkPaneContent: View {
  /// Where the button was as the pane opened, which it grows from and folds back into. Kept rather
  /// than followed: the button moves along the bar as the bars trade their buttons, and followed
  /// there, the fold landed at the bar's far end on iOS 26.
  @State private var buttonFrame: CGRect
  let morph: ConnectLinkMorph
  @Environment(Session.self) private var session
  /// The root's; absent only where a test or a preview hosts the pane alone.
  @Environment(ScreenPresenter.self) private var presenter: ScreenPresenter?
  @Environment(SignInFlow.self) private var signIn: SignInFlow?
  @Environment(\.openURL) private var openURL
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @State private var model: ConnectLinkModel
  @State private var isScanning = false
  @State private var scannerUnavailable: ConnectLinkModel.ScannerUnavailable?
  @State private var answer: GivenLinkAnswer?
  /// The screen a given link opens, once the pane has closed.
  @State private var handedOver: AppLink.Screen?
  /// The switch to the flagship a given link's answer was taken up on, once the pane has closed:
  /// the switch starts the signed-in screens over, the profile among them.
  @State private var switching: FlagshipOffer?
  /// Where the pane stands open, and its code in it, in the scene's space; nil until laid out.
  @State private var paneFrame: CGRect?
  @State private var codeFrame: CGRect?
  /// Counts copies of the link, each of which the phone answers with a tap.
  @State private var copies = 0

  init(session: Session, buttonFrame: CGRect, morph: ConnectLinkMorph) {
    _buttonFrame = State(initialValue: buttonFrame)
    self.morph = morph
    _model = State(initialValue: ConnectLinkModel(session: session))
  }

  static let corner = 32.0
  private static let cameraFade = Animation.easeInOut(duration: 0.25)
  nonisolated private static let space = "ConnectLinkPane.scene"
  /// The code's side at rest.
  static let codeSide = 256.0

  var body: some View {
    GeometryReader { scene in
      let origin = scene.frame(in: .global).origin
      // Every frame while it moves, from the clock: see ``ConnectLinkMorph``.
      TimelineView(.animation(paused: morph.motion == nil)) { timeline in
        ConnectLinkMorphScene(
          progress: morph.progress(at: timeline.date), isOpen: morph.isOpen,
          buttonFrame: buttonFrame.offsetBy(dx: -origin.x, dy: -origin.y), paneFrame: paneFrame,
          codeFrame: codeFrame, address: isScanning ? nil : model.linkAddress, dimming: dimming,
          close: close, camera: isScanning ? QRCodeScanner { give($0) } : nil,
          pane: pane(in: scene.size))
      }
    }
    .coordinateSpace(.named(Self.space))
    .ignoresSafeArea()
    .toolbar { chrome }
    .onChange(of: reduceMotion, initial: true) { morph.reducesMotion = reduceMotion }
    .accessibilityAction(.escape, close)
    .sensoryFeedback(.success, trigger: copies)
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
  }

  /// The pane as it stands open, centred a little above the screen's middle, where it reads as
  /// centred. The scene draws its glass and its code, growing both from the button.
  private func pane(in window: CGSize) -> some View {
    VStack(spacing: 16) {
      main
      if !isScanning { extras }
    }
    .padding(24)
    .frame(width: min(window.width - 48, Self.codeSide + 64))
    // The whole pane takes a touch, so a tap on its blanks leaves it open rather than reaching
    // the dim behind it.
    .contentShape(.rect(cornerRadius: Self.corner))
    .onTapGesture {}
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named(Self.space))
    } action: { frame in
      let isFirst = paneFrame == nil
      paneFrame = frame
      // Once the pane is laid out and its copy of the button drawn where the button is, on the
      // next turn: moved on the presentation's first frame, the growth would have no start to
      // grow from.
      if isFirst { Task { morph.coversButton = true } }
    }
    .accessibilityAddTraits(.isModal)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(.bottom, 40)
  }

  @ViewBuilder private var main: some View {
    if isScanning {
      // The code's room, so the pane keeps its size as the camera's window.
      Color.clear
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: Self.codeSide)
    } else if model.linkAddress != nil {
      // The scene draws the code here, unfolding it from the button's icon.
      Color.clear
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: Self.codeSide)
        .onGeometryChange(for: CGRect.self) {
          $0.frame(in: .named(Self.space))
        } action: {
          codeFrame = $0
        }
        .accessibilityHidden(true)
    } else if !model.isLinkRead {
      if let failure = model.linkLoadFailure {
        Text(ConnectLinkModel.linkLoadFailed + " " + failure)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
        Button("Try again") { Task { await model.load() } }
          .needsServer()
          .accentRow()
      } else {
        // The code's room, so the pane keeps its size as the code arrives.
        BubbleSpinner()
          .frame(maxWidth: Self.codeSide, maxHeight: Self.codeSide)
          .aspectRatio(1, contentMode: .fit)
          .accessibilityLabel(ConnectLinkModel.loading)
      }
    } else {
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
    }
  }

  /// What the pane says under the code: how a change went, why the scanner cannot run, and the
  /// answer to what it read.
  @ViewBuilder private var extras: some View {
    if model.isChangingLink {
      BubbleSpinner()
    } else if let failure = model.linkFailure {
      FieldMessage(failure)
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
          close()
        }
        .accentRow()
      }
      if let url = answer.browser {
        Button(GivenLinkAnswer.openInBrowser) { openURL(url) }
          .accentRow()
      }
    }
  }

  /// The close and the share in the page's top bar, and the bar at its foot, once the pane stands
  /// open.
  @ToolbarContentBuilder private var chrome: some ToolbarContent {
    if morph.isOpen {
      ToolbarItem(placement: .topBarLeading) {
        Button("Close", systemImage: "xmark", action: close)
      }
      if let address = model.linkAddress {
        ToolbarItem(placement: .topBarTrailing) {
          ShareLink(
            item: address, subject: Text(model.shareTitle),
            preview: SharePreview(model.shareTitle)
          ) {
            Label(ConnectLinkModel.shareButton, systemImage: "square.and.arrow.up")
          }
        }
      }
      ToolbarItem(placement: .bottomBar) { scanButton }
      if model.linkAddress != nil {
        BottomBarGap()
        ToolbarItem(placement: .bottomBar) { actions }
      }
    }
  }

  private var scanButton: some View {
    Button {
      if isScanning {
        withAnimation(Self.cameraFade) { isScanning = false }
      } else {
        Task { await startScanning() }
      }
    } label: {
      // Not a `Label`, which the bar draws as its icon alone.
      HStack(spacing: 6) {
        Image(systemName: isScanning ? "qrcode" : "qrcode.viewfinder")
        Text(isScanning ? ConnectLinkModel.showMyCode : ConnectLinkModel.scanButton)
      }
    }
  }

  private var actions: some View {
    Menu {
      Button(ConnectLinkModel.copyButton, systemImage: "doc.on.doc", action: copy)
      changeButton(.reset)
      changeButton(.remove)
    } label: {
      Label(ConnectLinkModel.actionsLabel, systemImage: "ellipsis")
    }
    // On the menu rather than its items, which leave with it as it closes.
    .confirmsConnectLinkChange(.reset, model: model)
    .confirmsConnectLinkChange(.remove, model: model)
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

  private func copy() {
    guard let address = model.linkAddress else { return }
    UIPasteboard.general.string = address.absoluteString
    copies += 1
  }

  private func close() {
    isScanning = false
    morph.close()
  }

  private func startScanning() async {
    answer = nil
    scannerUnavailable = await QRCodeScanner.unavailable()
    withAnimation(Self.cameraFade) { isScanning = scannerUnavailable == nil }
  }

  private func give(_ text: String) {
    withAnimation(Self.cameraFade) { isScanning = false }
    guard let url = AppLink.url(given: text) else {
      answer = .notALink
      return
    }
    switch AppLinkRouter.action(for: url, from: .given, state: session.state) {
    case .open(let screen):
      answer = nil
      handedOver = screen
      close()
    case .answer(let given):
      answer = given
    case .browser(let url):
      openURL(url)
    case .signIn(let token):
      close()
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

  /// Darker in dark mode, where a light dim over a black page barely shows.
  private var dimming: Double {
    colorScheme == .dark ? 0.6 : 0.35
  }
}

/// The whole of a rectangle less a rounded hole, filled even-odd.
private nonisolated struct Cutout: Shape {
  let hole: CGRect?
  let corner: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path(rect)
    if let hole {
      path.addRoundedRect(
        in: hole, cornerSize: CGSize(width: corner, height: corner), style: .continuous)
    }
    return path
  }
}

/// The bottom bar's two ends apart.
private struct BottomBarGap: ToolbarContent {
  var body: some ToolbarContent {
    if #available(iOS 26, *) {
      ToolbarSpacer(.flexible, placement: .bottomBar)
    } else {
      ToolbarItem(placement: .bottomBar) { Spacer() }
    }
  }
}

/// The presentation at one point of its progress: the glass grows from the button's circle to the
/// pane, the button's icon unfolds into the code as it moves to the code's place, the page dims,
/// and what else the pane holds fades in over the second half of the way. While the camera reads a
/// code it fills the screen in the page's place, softened like it everywhere but the pane, which
/// is a window onto it.
private struct ConnectLinkMorphScene<Pane: View, Camera: View>: View {
  let progress: CGFloat
  let isOpen: Bool
  let buttonFrame: CGRect
  let paneFrame: CGRect?
  let codeFrame: CGRect?
  /// The link the code is drawn for; nil where the pane shows something else in its place.
  let address: URL?
  let dimming: Double
  let close: () -> Void
  let camera: Camera?
  let pane: Pane

  var body: some View {
    let glass = buttonFrame.interpolated(to: paneFrame ?? buttonFrame, by: progress)
    let corner =
      buttonFrame.height / 2 + (ConnectLinkPaneContent.corner - buttonFrame.height / 2) * progress
    let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
    let icon = CGRect(
      x: buttonFrame.midX - ConnectQRToolbarItem.iconSide / 2,
      y: buttonFrame.midY - ConnectQRToolbarItem.iconSide / 2,
      width: ConnectQRToolbarItem.iconSide, height: ConnectQRToolbarItem.iconSide)
    ZStack(alignment: .topLeading) {
      if let camera {
        // Black until its first frame, which the view leaves clear: the page would show through
        // the pane's window. In at once, under the glass and code fading over it.
        camera
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color.black)
          .accessibilityLabel(ConnectLinkModel.scannerLabel)
          .transition(.identity)
      }
      BackdropBlur(amount: 0.3)
        .opacity(progress)
        .overlay(Color.black.opacity(progress * dimming))
        .mask {
          Cutout(hole: camera == nil ? nil : glass, corner: corner)
            .fill(style: FillStyle(eoFill: true))
        }
        .contentShape(.rect)
        .onTapGesture(perform: close)
        .accessibilityLabel("Close")
        .accessibilityAddTraits(.isButton)
      if camera == nil {
        Self.glass(in: shape)
          .frame(width: glass.width, height: glass.height)
          .position(x: glass.midX, y: glass.midY)
          .allowsHitTesting(false)
      }
      pane
        .opacity(min(max((progress - 0.5) / 0.5, 0), 1))
        .mask {
          shape
            .frame(width: glass.width, height: glass.height)
            .position(x: glass.midX, y: glass.midY)
        }
        .allowsHitTesting(isOpen)
      if let address {
        let code = icon.interpolated(to: codeFrame ?? icon, by: progress)
        ConnectQRCode(
          address: address.absoluteString, label: ConnectLinkModel.qrLabel,
          morph: min(max(1 - progress, 0), 1)
        )
        .frame(width: code.width, height: code.height)
        .position(x: code.midX, y: code.midY)
        .allowsHitTesting(false)
      } else {
        // With no code to unfold into, the icon fades as the glass grows.
        ConnectQRIcon()
          .frame(width: icon.width, height: icon.height)
          .position(x: icon.midX, y: icon.midY)
          .opacity(1 - min(progress / 0.3, 1))
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
  }

  /// The button's glass, or its material before iOS 26, so the copy matches it and the pane is
  /// the same glass grown.
  @ViewBuilder private static func glass(in shape: some Shape) -> some View {
    if #available(iOS 26, *) {
      Color.clear.glassEffect(.regular, in: shape)
    } else {
      shape.fill(.regularMaterial)
    }
  }
}

#Preview {
  @Previewable @State var morph = ConnectLinkMorph()
  @Previewable @State var buttonFrame = CGRect.zero
  NavigationStack {
    Color.teal.opacity(0.3)
      .ignoresSafeArea()
      .toolbar {
        if !morph.isOpen {
          ConnectQRToolbarItem(
            isCovered: morph.coversButton, onFrame: { buttonFrame = $0 }, onOpen: morph.open)
        }
      }
      .overlay {
        if morph.isPresented {
          ConnectLinkPane(buttonFrame: buttonFrame, morph: morph)
        }
      }
  }
  .environment(ScreenPresenter())
  .environment(
    Session.stub(
      transport: StubTransport(routes: [
        "GET user/connect-link": .json(
          #"{"token":"9f86d081884c7d659a2feaa0c55ad015","#
            + #""created_at":"2026-11-01T10:00:00Z"}"#)
      ])))
}
