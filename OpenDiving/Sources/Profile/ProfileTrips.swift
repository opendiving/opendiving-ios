import OpenDivingKit
import SwiftUI

/// The profile's *Trips*: the diver's trips, the latest first, each opening its page.
struct ProfileTrips: View {
  let list: PagedList<TripRead>
  let units: UnitPreferences

  var body: some View {
    LazyVStack(spacing: 12) {
      switch list.phase {
      case .idle, .loading:
        EmptyOrErrorView(status: .loading)
          .padding(.top, 32)
      case .failed(let error):
        EmptyOrErrorView(status: .failed(message: Self.failure(error))) {
          Task { await list.load() }
        }
      case .loaded where list.items.isEmpty:
        EmptyOrErrorView(
          status: .empty(
            icon: .luggage, title: "No trips yet",
            message: "Add one with the + button at the top right, or when logging a dive."))
      case .loaded:
        if let lastUpdated = list.lastUpdated {
          LastUpdatedLine(date: lastUpdated)
        }
        ForEach(list.items) { trip in
          NavigationLink {
            TripDetailView(tripUUID: trip.uuid)
          } label: {
            RecordCardView(content: TripSummary.card(trip, units: units), icon: .tabLuggage)
          }
          .buttonStyle(.plain)
          .onAppear { Task { await list.loadMore(after: trip) } }
        }
        LoadMoreFooter(list: list)
      }
    }
  }
}

extension ProfileTrips {
  /// The trips' list, over the account's copy of the pages it has shown; with no route it asks
  /// for nothing.
  static func list(_ session: Session) -> PagedList<TripRead> {
    PagedList(session: session, cache: .trips, routed: true) { client, page, itemsPerPage in
      try await client.trips(page: page, itemsPerPage: itemsPerPage)
    }
  }

  /// What a failed first page says: offline, that the trips show once they can be read.
  static func failure(_ error: APIError) -> String {
    error.isUnreachable ? OfflineText.tripsNotShown : "Failed to load trips. Please try again."
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  let list = ProfileTrips.list(session)
  NavigationStack {
    ScrollView {
      ProfileTrips(list: list, units: .metric)
        .padding()
    }
    .task { await list.load() }
  }
  .environment(session)
}
