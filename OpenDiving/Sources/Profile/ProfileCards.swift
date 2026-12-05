import OpenDivingKit
import SwiftUI

/// The profile's *Cards*: the way to the check-in sheet a dive centre's desk reads, what is
/// waiting to sync, then the diver's c-cards, newest certified first, each over its front image
/// at the card's shape and opening its pane — the pages the phone has shown first, from its copy.
struct ProfileCards: View {
  let list: PagedList<CertificationRead>
  let checkin: CheckinSheetModel
  let pictures: PictureCache
  @State private var opened: CertificationRead?

  var body: some View {
    LazyVStack(spacing: 12) {
      NavigationLink {
        CheckinSheetScreen(model: checkin, pictures: pictures)
      } label: {
        MenuRowLabel(title: CheckinSheetScreen.title, icon: .clipboardList)
          .background(Color.cardFill, in: .formSection)
      }
      .buttonStyle(.plain)
      PendingSection()
      switch list.phase {
      case .idle, .loading:
        EmptyOrErrorView(status: .loading)
          .padding(.top, 32)
      case .failed(let error):
        EmptyOrErrorView(status: .failed(message: Self.failure(error))) {
          Task { await list.refresh() }
        }
      case .loaded where list.items.isEmpty:
        EmptyOrErrorView(
          status: .empty(icon: .badgeCheck, title: Self.emptyTitle, message: Self.emptyMessage))
        NavigationLink {
          CertificationFormView(mode: .create)
        } label: {
          Label(Self.emptyAction, systemImage: "plus")
        }
        .brandProminentButton()
      case .loaded:
        if let lastUpdated = list.lastUpdated {
          LastUpdatedLine(date: lastUpdated)
        }
        let today = CalendarDate.today()
        ForEach(list.items) { certification in
          Button {
            opened = certification
          } label: {
            CertificationCardView(
              certificationUUID: certification.uuid,
              content: CertificationCardContent(certification, today: today))
          }
          .buttonStyle(.plain)
          .onAppear { Task { await list.loadMore(after: certification) } }
        }
        LoadMoreFooter(list: list)
      }
    }
    .certificationSheet($opened)
  }
}

extension ProfileCards {
  static let emptyTitle = "No certifications yet"
  static let emptyMessage = "Add your c-cards so you always have them on hand at the dive shop."
  static let emptyAction = "Add your first certification"
  /// Said in place of the list when its first page failed, as the web's toast says it.
  static let failed = "Failed to load certifications. Please try again."

  /// What a failed first page says: offline, that the list shows once it can be read.
  static func failure(_ error: APIError) -> String {
    error.isUnreachable ? OfflineText.certificationsNotShown : failed
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  let list = PagedList.certifications(session)
  NavigationStack {
    ScrollView {
      ProfileCards(
        list: list, checkin: CheckinSheetModel(session: session), pictures: PictureCache()
      )
      .padding()
    }
    .task { await list.load() }
  }
  .environment(session)
  .environment(OutboxModel(session: session))
  .environment(InboxModel(session: session))
}
