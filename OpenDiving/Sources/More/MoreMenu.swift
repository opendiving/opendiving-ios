import OpenDivingKit
import SwiftUI

/// The profile's *More*: the rest of the logbook, a row each in the web's navigation order less
/// what the other tabs and the sites map hold, in one card. Each row pushes its own screen, and the
/// menu reads nothing of its own.
struct MoreMenu: View {
  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(MoreRow.allCases.enumerated()), id: \.element) { index, row in
        if index > 0 {
          ListRowDivider(leading: 52, trailing: 16)
        }
        NavigationLink {
          row.destination
        } label: {
          MenuRowLabel(title: row.title, icon: row.icon)
        }
        .buttonStyle(.plain)
      }
    }
    .background(Color.cardFill, in: .formSection)
  }
}

/// One of the menu's rows, declared in the menu's order.
enum MoreRow: Hashable, CaseIterable {
  case aquaticLife, gear, courses, people, contacts

  var title: String {
    switch self {
    case .aquaticLife: "Aquatic Life"
    case .gear: "Gear"
    case .courses: "Courses"
    case .people: "People"
    case .contacts: "Contacts"
    }
  }

  var icon: OpenDivingKit.Icon {
    switch self {
    case .aquaticLife: .fish
    case .gear: .backpack
    case .courses: .graduationCap
    case .people: .users
    case .contacts: .bookUser
    }
  }

  @ViewBuilder var destination: some View {
    switch self {
    case .aquaticLife: AquaticLifeListView()
    case .gear: GearListView()
    case .courses: CourseListView()
    case .people: PeopleListView()
    case .contacts: ContactListView()
    }
  }
}

#Preview {
  NavigationStack {
    ScrollView {
      MoreMenu()
        .padding()
    }
  }
  .environment(Session.stub(transport: StubTransport(routes: [:])))
}
