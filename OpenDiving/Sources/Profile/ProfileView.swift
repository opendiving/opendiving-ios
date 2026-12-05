import OpenDivingKit
import SwiftUI

/// The diver's own page, opened from the sites map by their picture: their name over the places
/// their trips went, with the logbook's figures, as the web's Home has it; the way back to the
/// map, the dive-computer button, the menu that makes a new record, the QR code that opens the
/// diver's connect link, and the settings in the top bar; their picture, which opens *Account*;
/// and under the head their dives, their trips, their c-cards under the way to their check-in
/// sheet, or *More*, the menu of the rest, one at a time.
struct ProfileView: View {
  let page: ProfilePage

  var body: some View {
    ProfileContent(page: page)
  }
}

/// Where the top bar's buttons and the picture lead.
private enum ProfileRoute: Hashable {
  case diveComputer, settings, account
  case create(CreateItem)
}

private struct ProfileContent: View {
  @Bindable var page: ProfilePage
  @Environment(Session.self) private var session
  @Environment(\.dismiss) private var dismiss
  @State private var route: ProfileRoute?
  @State private var connectLink = ConnectLinkMorph()
  @State private var tabsStuck = false
  @State private var scroll = ScrollPosition(edge: .top)
  @State private var tabsTop: CGFloat = 0
  @State private var reselect = TabsReselect.head

  private var avatar: AvatarModel { page.avatar }
  private var model: ProfileModel { page.model }
  private var dives: PagedList<DiveListItem> { page.dives }
  private var numbering: DiveNumberingModel { page.numbering }
  private var trips: PagedList<TripRead> { page.trips }
  private var certifications: PagedList<CertificationRead> { page.certifications }
  private var checkin: CheckinSheetModel { page.checkin }
  private var pictures: PictureCache { page.pictures }
  private var section: ProfileSection { page.section }

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        // Closer than the sections below: the head's own padding already parts them.
        VStack(spacing: 8) {
          // Three figures to a row on a phone's width, the six in two rows.
          HeroView(
            content: model.hero(today: .today()), detailsOnGlass: true, figureMinWidth: 100
          ) {
            Button {
              route = .account
            } label: {
              UserAvatarView(initials: avatar.initials, picture: avatar.data, side: 52)
                .background(Color(.tertiarySystemFill), in: Circle())
                // In the name's colour, ringing the picture off the glass in either appearance.
                .overlay { Circle().strokeBorder(Color.primary, lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Account")
          }
          ScrollingSectionTabs(
            selection: $page.section, isStuck: $tabsStuck, top: $tabsTop,
            onReselect: scrollOnReselect)
        }
        Group {
          switch section {
          case .dives:
            ProfileDives(
              list: dives, numbering: numbering.description, units: session.units)
          case .trips: ProfileTrips(list: trips, units: session.units)
          case .cards:
            ProfileCards(list: certifications, checkin: checkin, pictures: pictures)
          case .more: MoreMenu()
          }
        }
        .padding(.horizontal)
        .hiddenUnderTopBar()
      }
      .coordinateSpace(.pageContent)
      .padding(.bottom)
    }
    .scrollPosition($scroll)
    .tabsReselect($reselect, tabsTop: tabsTop)
    .overlay(alignment: .top) {
      StuckSectionTabs(selection: $page.section, isStuck: tabsStuck, onReselect: scrollOnReselect)
    }
    .background(Color.pageBackground)
    .heroUnderTopBar { [model, dives, numbering, trips, certifications, checkin, section] in
      async let head: Void = model.refresh()
      switch section {
      case .dives:
        async let numbered: Void = numbering.load()
        await dives.refresh()
        await numbered
      case .trips: await trips.refresh()
      case .cards:
        async let sheet: Void = checkin.refresh()
        await certifications.refresh()
        await sheet
      case .more: break
      }
      await head
    }
    .navigationTitle(session.user?.name ?? "Profile")
    .navigationBarTitleDisplayMode(.inline)
    // The title names the page in the back button's history; the head says it on screen.
    .toolbar(removing: .title)
    // The way back is to the map, which a map says better than a chevron.
    .navigationBarBackButtonHidden()
    .swipesBackWithoutBackButton(isEnabled: !connectLink.isPresented)
    .toolbar {
      // The connect link's pane trades these for its own while it stands open. Its button stays,
      // hidden under the pane, rather than leave the bar and rejoin it: on iOS 26 it drew a square
      // as it rejoined.
      if !connectLink.isOpen {
        ToolbarItem(placement: .topBarLeading) {
          Button("Map", systemImage: "map") { dismiss() }
        }
        ToolbarIslandGap(placement: .topBarLeading)
        DiveComputerToolbarItem { route = .diveComputer }
      }
      ConnectQRToolbarItem(morph: connectLink)
      if !connectLink.isOpen {
        ToolbarIslandGap()
        ToolbarItemGroup(placement: .topBarTrailing) {
          CreateMenu { route = .create($0) }
          Button("Settings", systemImage: "gearshape") { route = .settings }
        }
      }
    }
    .navigationDestination(item: $route) { route in
      switch route {
      case .diveComputer: DiveComputerView()
      case .settings: SettingsView()
      case .account: AccountScreen()
      case .create(let item): item.destination
      }
    }
    .connectLinkPane(connectLink)
    .task {
      await model.refresh()
      await model.followRoute()
    }
    .task(id: session.user?.avatarSha256) { await avatar.load() }
    // Each section reads when it is shown, again on return while it shows only the phone's
    // copy, since a switch or a push cancels the read, and again when a route appears. The
    // check-in sheet is read behind *Cards* on every visit, so the phone's copy is current for the
    // desk whether or not its page is opened.
    .task(id: section) {
      switch section {
      case .dives:
        async let numbered: Void = numbering.load()
        await dives.showFollowingRoute()
        await numbered
      case .trips: await trips.showFollowingRoute()
      case .cards:
        checkin.load()
        async let sheet: Void = checkin.refresh()
        await certifications.showFollowingRoute()
        await sheet
      case .more: break
      }
    }
  }

  private func scrollOnReselect() {
    withAnimation { scroll.scroll(to: reselect) }
  }
}

#Preview {
  let session = DivePreviewData.session
  NavigationStack {
    ProfileView(page: ProfilePage(session: session, avatar: AvatarModel(session: session)))
  }
  .environment(session)
  .environment(SignInFlow(session: session))
  .environment(InboxModel(session: session))
  .environment(OutboxModel(session: session))
  .environment(
    DiveComputerDownloads(
      engine: DiveComputerEngine(
        session: session,
        makeLink: { LibDCDiveComputerLink(manager: nil, defaults: .standard) },
        generator: DiveComputerView.generator)))
}
