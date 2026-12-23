import OpenDivingKit
import SwiftUI

/// A record page's dives — a gear item's, a course's, a person's, a species' — a page at a time
/// as cards each opening the dive's page, under the content's title where it has one. While the
/// list holds none it is the empty state alone, over `emptyAction`: *Log a dive* unless the page
/// gives another.
struct RecordDivesSection<EmptyAction: View>: View {
  let list: PagedList<DiveListItem>
  let content: RecordDivesContent
  let units: UnitPreferences
  @ViewBuilder let emptyAction: () -> EmptyAction

  var body: some View {
    switch list.phase {
    case .idle, .loading:
      titled {
        BubbleSpinner()
          .frame(maxWidth: .infinity)
      }
    case .failed(let error):
      titled {
        Text(error.isUnreachable ? OfflineText.divesNotShown : RecordDivesContent.failed)
          .font(.subheadline)
          .foregroundStyle(.secondary)
        Button("Try again") { Task { await list.load() } }
          .brandBorderedButton()
      }
    case .loaded where list.items.isEmpty:
      ContentUnavailableView {
        Label(content.emptyTitle, icon: .dive)
      } description: {
        Text(content.emptyMessage)
      } actions: {
        emptyAction()
      }
    case .loaded:
      titled {
        DiveCardLinks(items: list.items, units: units)
        PageEndTrigger(list: list)
        LoadMoreFooter(list: list)
      }
    }
  }

  private func titled(@ViewBuilder _ rows: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      if let title = content.title {
        SectionTitle(title: title, icon: .dive)
      }
      VStack(alignment: .leading, spacing: 12) {
        rows()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

extension RecordDivesSection where EmptyAction == RecordDivesLogDive {
  /// The section whose empty state logs a dive, the form opening on `logDive`.
  init(
    list: PagedList<DiveListItem>, content: RecordDivesContent, units: UnitPreferences,
    logDive: DiveFormMode
  ) {
    self.init(list: list, content: content, units: units) {
      RecordDivesLogDive(label: content.logDiveLabel, mode: logDive)
    }
  }
}

/// The empty state's *Log a dive*, in a dive's coral as a course's *Add dives* is, opening the
/// dive form on `mode`.
struct RecordDivesLogDive: View {
  let label: String
  let mode: DiveFormMode

  var body: some View {
    NavigationLink {
      DiveFormView(mode: mode)
    } label: {
      Label(label, systemImage: "plus")
    }
    .brandProminentButton(.brandCoral)
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  let list = PagedList<DiveListItem>(session: session) { client, page, itemsPerPage in
    try await client.dives(page: page, itemsPerPage: itemsPerPage)
  }
  NavigationStack {
    ScrollView {
      RecordDivesSection(list: list, content: .person, units: .metric, logDive: .create)
        .padding()
    }
    .task { await list.load() }
  }
  .environment(session)
}
