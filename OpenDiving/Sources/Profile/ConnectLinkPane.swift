import CoreText
import OpenDivingKit
import SwiftUI
import UIKit

/// The profile's QR button grown into a pane over a field of the app's icons, which ripples where
/// it is touched: the diver's connect link as a QR code alone, or the way to make one while there
/// is none. A finger can carry the pane off, shrinking it toward the top or the foot of the screen,
/// where letting it go folds it back into the button, as ``ConnectLinkMorph`` has it. It puts its
/// controls in the page's own bars, which trade them for the page's buttons as between two pages:
/// the close in the top-left corner and the share in the top-right, and a bar at the foot holding
/// the scanner for somebody else's link and the menu that copies, resets and removes the link. The
/// page hides its own buttons while ``ConnectLinkMorph/isOpen``.
///
/// A scanned link the app acts on closes the pane, its screen opening as it closes, and one it does
/// not act on is answered in the pane: a connect link on the flagship with the switch there, which
/// closes the pane first.
struct ConnectLinkPane: View {
  let morph: ConnectLinkMorph
  @Environment(Session.self) private var session

  var body: some View {
    ConnectLinkPaneContent(session: session, morph: morph)
  }
}

extension View {
  /// The connect link's pane over this view while `morph` presents it.
  func connectLinkPane(_ morph: ConnectLinkMorph) -> some View {
    overlay {
      if morph.isPresented { ConnectLinkPane(morph: morph) }
    }
    // Its own close is the way out while it stands.
    .interactiveDismissDisabled(morph.isPresented)
  }

  /// This button as the one `morph`'s pane grows out of and folds back into: it says where it is
  /// drawn, and steps aside while the pane's copy of it stands in its place. `glass` is the size of
  /// a glass drawn around it by something else, centred on it, as a top bar's around its item.
  func growsConnectLinkPane(_ morph: ConnectLinkMorph, glass: CGSize? = nil) -> some View {
    onGeometryChange(for: CGRect.self) {
      let frame = $0.frame(in: .global)
      guard let glass else { return frame }
      return CGRect(
        x: frame.midX - glass.width / 2, y: frame.midY - glass.height / 2,
        width: glass.width, height: glass.height)
    } action: {
      morph.buttonFrame = $0
    }
    .opacity(morph.coversButton ? 0 : 1)
    .allowsHitTesting(!morph.coversButton)
    .accessibilityHidden(morph.coversButton)
  }
}

private struct ConnectLinkPaneContent: View {
  let morph: ConnectLinkMorph
  @Environment(Session.self) private var session
  /// The root's; absent only where a test or a preview hosts the pane alone.
  @Environment(ScreenPresenter.self) private var presenter: ScreenPresenter?
  @Environment(SignInFlow.self) private var signIn: SignInFlow?
  @Environment(\.openURL) private var openURL
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @State private var model: ConnectLinkModel
  /// The camera is on, under the pane, from the tap on *Scan a code*.
  @State private var isScanning = false
  /// The camera, on, has drawn its first frame.
  @State private var cameraDraws = false
  /// The code is drawn. It goes as *Scan a code* is tapped, ahead of the camera, which takes a
  /// moment to draw, and comes back over the camera.
  @State private var showsCode = true
  /// The camera is shown once it draws, softened around the pane and through it as a window, the
  /// glass fading as it comes.
  @State private var showsCamera = false
  /// The camera is whole where the pane is, under the glass, for as long as the pane is any part
  /// of a window onto it: fading there with the rest, it would let the page through the window.
  @State private var cameraFillsPane = false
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
  /// A finger holds the pane.
  @GestureState private var isHeld = false

  init(session: Session, morph: ConnectLinkMorph) {
    self.morph = morph
    _model = State(initialValue: ConnectLinkModel(session: session))
  }

  static let corner = 32.0
  static let cameraFade = Animation.easeInOut(duration: 0.25)
  /// Behind the glass, ahead of the window, which opens slowly at first.
  static let behindGlass = Animation.easeOut(duration: 0.1)
  nonisolated private static let space = "ConnectLinkPane.scene"
  /// The scene as the pane stands in it open, which a finger holding the pane carries with it: the
  /// pane and its code are measured in it as they stand, wherever they are drawn.
  nonisolated private static let restSpace = "ConnectLinkPane.rest"
  /// The code's side at rest.
  static let codeSide = 256.0
  /// Rounded, as the code's modules are.
  static let handleFace: UIFont = {
    let system = UIFont.systemFont(ofSize: 100, weight: .semibold)
    return UIFont(
      descriptor: system.fontDescriptor.withDesign(.rounded) ?? system.fontDescriptor, size: 100)
  }()

  var body: some View {
    GeometryReader { scene in
      let origin = scene.frame(in: .global).origin
      // Every frame while it moves, from the clock: see ``ConnectLinkMorph``.
      TimelineView(.animation(paused: !morph.isMoving)) { timeline in
        ConnectLinkMorphScene(
          progress: morph.progress(at: timeline.date), hold: morph.hold(at: timeline.date),
          isOpen: morph.isOpen,
          buttonFrame: morph.openedFrom.offsetBy(dx: -origin.x, dy: -origin.y),
          paneFrame: paneFrame,
          codeFrame: codeFrame, address: model.linkAddress, shade: shade, wash: wash,
          close: close,
          camera: isScanning
            ? QRCodeScanner(found: { give($0) }, draws: { cameraDrew() }) : nil,
          showsCode: showsCode, showsCamera: showsCamera, cameraFillsPane: cameraFillsPane,
          pane: pane(in: scene.size, origin: origin))
      }
    }
    .coordinateSpace(.named(Self.space))
    .ignoresSafeArea()
    .toolbar { chrome }
    .onChange(of: reduceMotion, initial: true) { morph.reducesMotion = reduceMotion }
    .accessibilityAction(.escape, close)
    .sensoryFeedback(.success, trigger: copies)
    // A cancelled gesture says nothing of its end, which would leave the pane where it was carried.
    // On the next turn, after a gesture that did end has let the pane go itself.
    .onChange(of: isHeld) {
      if !isHeld { Task { morph.drop() } }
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
  }

  /// The pane as it stands open, centred a little above the screen's middle, where it reads as
  /// centred. The scene draws its glass and its code, growing both from the button.
  private func pane(in window: CGSize, origin: CGPoint) -> some View {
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
    .gesture(holding(height: window.height, origin: origin))
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named(Self.restSpace))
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
    .coordinateSpace(.named(Self.restSpace))
  }

  /// The pane taken up by a finger anywhere on it and carried.
  private func holding(height: CGFloat, origin: CGPoint) -> some Gesture {
    DragGesture(coordinateSpace: .named(Self.space))
      .updating($isHeld) { _, isHeld, _ in isHeld = true }
      .onChanged {
        morph.carry(from: $0.startLocation, by: $0.translation, height: height, at: $0.time)
      }
      .onEnded { value in
        let button = morph.openedFrom.offsetBy(dx: -origin.x, dy: -origin.y)
        if morph.letGo(
          velocity: value.velocity, at: value.time, pane: paneFrame ?? button, button: button)
        {
          stopScanning()
        }
      }
  }

  @ViewBuilder private var main: some View {
    if isScanning || model.linkAddress != nil {
      VStack(spacing: 0) {
        // The code's room: the scene draws the code here, unfolding it from the button's icon,
        // and the pane keeps its size as the camera's window.
        codeRoom(
          Color.clear
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: Self.codeSide)
        )
        .accessibilityHidden(true)
        if let handle = model.handle, let address = model.linkAddress {
          handleLabel(handle, under: address)
        }
      }
    } else if !model.isLinkRead {
      if let failure = model.linkLoadFailure {
        Text(ConnectLinkModel.linkLoadFailed + " " + failure)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
        Button("Try again") { Task { await model.load() } }
          .needsServer()
          .accentRow()
      } else {
        // The code's room and the username under it, so the pane keeps its size as the code
        // arrives.
        VStack(spacing: 0) {
          codeRoom(
            BubbleSpinner()
              .frame(maxWidth: Self.codeSide, maxHeight: Self.codeSide)
              .aspectRatio(1, contentMode: .fit)
          )
          .accessibilityLabel(ConnectLinkModel.loading)
          if let handle = model.handle, let address = model.standInAddress {
            handleLabel(handle, under: address)
          }
        }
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

  /// `room` as where the scene draws the code.
  private func codeRoom(_ room: some View) -> some View {
    room.onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named(Self.restSpace))
    } action: {
      codeFrame = $0
    }
  }

  /// The diver's username under the code, as wide as the symbol, which its quiet zone leaves
  /// narrower than the code's room; the quiet zone under the symbol is the gap above it. It goes
  /// with the code while the camera reads.
  private func handleLabel(_ handle: String, under address: URL) -> some View {
    let room = codeFrame.map { Double($0.width) } ?? Self.codeSide
    let margin = room * ConnectQRCode.marginShare(address.absoluteString)
    return InkFittedText(text: handle, face: Self.handleFace, width: room - 2 * margin)
      .foregroundStyle(ConnectQRSymbol.ink(colorScheme))
      // The pane's padding under the username, as over the code: its own and the quiet zone's.
      .padding(.bottom, margin)
      .opacity(showsCode ? 1 : 0)
      .accessibilityHidden(!showsCode)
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
      Text(scannerUnavailable.reason)
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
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
  /// open. The share and the menu act on the code, and are gone while the camera reads.
  @ToolbarContentBuilder private var chrome: some ToolbarContent {
    if morph.isOpen {
      ToolbarItem(placement: .topBarLeading) {
        Button("Close", systemImage: "xmark", action: close)
      }
      if let address = model.linkAddress, !isScanning {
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
        // Kept while the camera reads, so the scan button stays under the finger that tapped it.
        BottomBarGap()
        if !isScanning {
          ToolbarItem(placement: .bottomBar) { actions }
        }
      }
    }
  }

  private var scanButton: some View {
    Button {
      if isScanning {
        hideCamera()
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
    stopScanning()
    morph.close()
  }

  /// The camera off at once and the code back, as the pane closes.
  private func stopScanning() {
    isScanning = false
    cameraDraws = false
    showsCode = true
    showsCamera = false
    cameraFillsPane = false
  }

  private func startScanning() async {
    answer = nil
    scannerUnavailable = await QRCodeScanner.unavailable()
    guard scannerUnavailable == nil else { return }
    withAnimation(Self.cameraFade) {
      isScanning = true
      showsCode = false
    }
  }

  private func cameraDrew() {
    cameraDraws = true
    showCamera()
  }

  /// The camera around the pane and through it, as the glass goes, once it draws.
  private func showCamera() {
    guard cameraDraws, isScanning, !showsCode, !showsCamera else { return }
    withAnimation(Self.behindGlass) { cameraFillsPane = true }
    withAnimation(Self.cameraFade) { showsCamera = true }
  }

  /// The code back over the camera, which is turned off once it is hidden.
  private func hideCamera() {
    guard isScanning else { return }
    withAnimation(Self.cameraFade) {
      showsCode = true
      showsCamera = false
    } completion: {
      withAnimation(Self.behindGlass) {
        cameraFillsPane = false
      } completion: {
        isScanning = false
        cameraDraws = false
      }
    }
  }

  private func give(_ text: String) {
    hideCamera()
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

  /// The appearance's own shade, which the page or the camera is washed in around the pane.
  private var shade: Color { colorScheme == .dark ? .black : .white }

  /// How strongly: more in dark mode, where a wash over a black page barely shows.
  private var wash: Double { colorScheme == .dark ? 0.6 : 0.45 }
}

/// The four corners of a viewfinder: each the turn of a rounded rectangle's corner, running on a
/// little along both sides.
private nonisolated struct ViewfinderCorners: Shape {
  let radius: CGFloat
  /// How far each corner runs along the sides past its turn.
  let run: CGFloat

  func path(in rect: CGRect) -> Path {
    let radius = min(radius, rect.width / 2, rect.height / 2)
    let reach = min(radius + run, rect.width / 2, rect.height / 2)
    var path = Path()
    let corners = [
      (CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0),
      (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
      (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0),
      (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0),
    ]
    for (corner, across, down) in corners {
      path.move(to: CGPoint(x: corner.x, y: corner.y + down * reach))
      path.addArc(
        tangent1End: corner, tangent2End: CGPoint(x: corner.x + across * reach, y: corner.y),
        radius: radius)
      path.addLine(to: CGPoint(x: corner.x + across * reach, y: corner.y))
    }
    return path
  }
}

/// One line of text in `face` at the size at which its ink, rather than its advance, spans
/// `width`, centred by its ink: a shorter text is set larger. It ends at its ink's foot, so what
/// follows it is measured from the letters rather than from the line's descent.
private struct InkFittedText: View {
  let text: String
  /// The typeface, at any size.
  let face: UIFont
  let width: Double

  var body: some View {
    let fit = Self.fit(text, in: face, width: width)
    // The measured font itself, which Bold Text would otherwise make wider than measured.
    Text(text)
      .font(Font(fit.font))
      .fixedSize()
      .offset(x: fit.shift)
      .frame(width: width, height: fit.height, alignment: .top)
  }

  private struct Fit {
    let font: UIFont
    /// How far the ink's centre sits off the line's.
    let shift: Double
    /// From the line's top to the ink's foot.
    let height: Double
  }

  /// Measured again at the size the last measure gave: the system font's tracking, and so the
  /// ink's width, does not scale with its size.
  private static func fit(_ text: String, in face: UIFont, width: Double) -> Fit {
    var font = face
    for _ in 0..<3 {
      let ink = CTLineGetImageBounds(line(text, font), nil)
      guard ink.width > 0, width > 0 else { break }
      font = font.withSize(font.pointSize * width / ink.width)
    }
    let line = line(text, font)
    let ink = CTLineGetImageBounds(line, nil)
    return Fit(
      font: font, shift: CTLineGetTypographicBounds(line, nil, nil, nil) / 2 - ink.midX,
      height: font.ascender - ink.minY)
  }

  private static func line(_ text: String, _ font: UIFont) -> CTLine {
    CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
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

/// The presentation at one point of its progress, carried where a finger holds it: the glass grows
/// from the button's circle to the pane, clearing into a blur of what is behind it, the button's
/// icon unfolds into the code as it moves to the code's place, the icons fade in over the softened
/// page, and what else the pane holds fades in over the second half of the way. While the camera
/// reads a code it fills the screen in the page's place, softened like it everywhere but the pane,
/// which is a window onto it, fading in as the pane's blur and the icons fade out, the code having
/// gone ahead of it; a tap beside the pane then closes it.
private struct ConnectLinkMorphScene<Pane: View, Camera: View>: View {
  let progress: CGFloat
  /// Where a finger carries the pane, the glass and the code from where they stand open.
  let hold: PaneHold?
  let isOpen: Bool
  let buttonFrame: CGRect
  let paneFrame: CGRect?
  let codeFrame: CGRect?
  /// The link the code is drawn for; nil where the pane shows something else in its place.
  let address: URL?
  /// What the page is washed in around the pane, and how strongly, as the pane has grown.
  let shade: Color
  let wash: Double
  let close: () -> Void
  /// The camera, on under everything while the pane reads a code.
  let camera: Camera?
  let showsCode: Bool
  let showsCamera: Bool
  let cameraFillsPane: Bool
  let pane: Pane

  var body: some View {
    let scale = hold?.scale ?? 1
    let glass = buttonFrame.interpolated(
      to: paneFrame?.carried(by: hold) ?? buttonFrame, by: progress)
    let corner =
      buttonFrame.height / 2
      + (ConnectLinkPaneContent.corner * scale - buttonFrame.height / 2) * progress
    let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
    let icon = CGRect(
      x: buttonFrame.midX - ConnectQRToolbarItem.iconSide / 2,
      y: buttonFrame.midY - ConnectQRToolbarItem.iconSide / 2,
      width: ConnectQRToolbarItem.iconSide, height: ConnectQRToolbarItem.iconSide)
    ZStack(alignment: .topLeading) {
      if let camera {
        // The wash's shade where a frame the camera has yet to draw would leave the page showing
        // through the window.
        shape
          .fill(shade)
          .placed(glass)
          .opacity(cameraFillsPane ? 1 : 0)
          .accessibilityHidden(true)
          .transition(.identity)
        camera
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .mask {
            ZStack(alignment: .topLeading) {
              // Never quite clear while it waits: a camera taken for hidden draws nothing, and
              // would start only as it is shown, a frame or two late.
              Rectangle().opacity(showsCamera ? 1 : 0.01)
              shape
                .placed(glass)
                .opacity(cameraFillsPane ? 1 : 0)
            }
          }
          .accessibilityLabel(ConnectLinkModel.scannerLabel)
          .accessibilityHidden(!showsCamera)
          // Gone at once: brought back on its way out, it would show its last frame, then black.
          .transition(.identity)
      }
      BackdropBlur(amount: 0.3)
        .opacity(progress)
        .overlay(shade.opacity(progress * wash))
        // A window onto the camera where the pane is.
        .mask {
          ZStack(alignment: .topLeading) {
            Rectangle()
            shape
              .placed(glass)
              .opacity(showsCamera ? 1 : 0)
              .blendMode(.destinationOut)
          }
          .compositingGroup()
        }
        .contentShape(.rect)
        .onTapGesture(perform: close)
        .accessibilityLabel("Close")
        .accessibilityAddTraits(.isButton)
      IconWavesView()
        .opacity(progress)
        .opacity(showsCamera ? 0 : 1)
        .allowsHitTesting(!showsCamera)
      // The button's glass as it grows, turning into a clear blur of the icons as it becomes the
      // pane.
      BarGlass(shape: shape)
        .placed(glass)
        .opacity(1 - progress)
        .opacity(showsCamera ? 0 : 1)
        .allowsHitTesting(false)
      BackdropBlur(amount: 0.08)
        .clipShape(shape)
        .overlay(shape.stroke(.primary.opacity(0.09), lineWidth: 1))
        .placed(glass)
        .opacity(progress)
        .opacity(showsCamera ? 0 : 1)
        .allowsHitTesting(false)
      // The window onto the camera marked at its corners, as a viewfinder's, each turning with the
      // pane's.
      let inset = 16.0
      ViewfinderCorners(radius: max(corner - inset, 0), run: 28)
        .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
        .padding(inset)
        .placed(glass)
        .opacity(showsCamera ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      let shift = hold?.shift ?? .zero
      pane
        .scaleEffect(scale, anchor: .topLeading)
        .offset(x: shift.x, y: shift.y)
        .opacity(min(max((progress - 0.5) / 0.5, 0), 1))
        .mask {
          shape
            .placed(glass)
        }
        .allowsHitTesting(isOpen)
      if let address {
        let code = icon.interpolated(to: codeFrame?.carried(by: hold) ?? icon, by: progress)
        ConnectQRCode(
          address: address.absoluteString, label: ConnectLinkModel.qrLabel,
          morph: min(max(1 - progress, 0), 1)
        )
        .placed(code)
        .opacity(showsCode ? 1 : 0)
        .accessibilityHidden(!showsCode)
        .allowsHitTesting(false)
      } else {
        // With no code to unfold into, the icon fades as the glass grows.
        ConnectQRIcon()
          .placed(icon)
          .opacity(1 - min(Double(progress) / 0.3, 1))
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
  }
}

extension View {
  /// This view laid out over `rect`, in its container's space.
  fileprivate func placed(_ rect: CGRect) -> some View {
    frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
  }
}

extension CGRect {
  /// This part of the pane as it stands open, where `hold` carries it.
  fileprivate func carried(by hold: PaneHold?) -> CGRect {
    guard let hold else { return self }
    let origin = hold.carried(SIMD2(Double(minX), Double(minY)))
    return CGRect(x: origin.x, y: origin.y, width: width * hold.scale, height: height * hold.scale)
  }
}

#Preview {
  @Previewable @State var morph = ConnectLinkMorph()
  NavigationStack {
    Color.teal.opacity(0.3)
      .ignoresSafeArea()
      .toolbar { ConnectQRToolbarItem(morph: morph) }
      .connectLinkPane(morph)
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
