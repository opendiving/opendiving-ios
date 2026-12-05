import OpenDivingKit
import SwiftUI

/// The dive page's profile card: one chart of every recording that carries a profile, and what
/// each computer recorded. Profiles are not kept on the phone, so on a dive shown from its copy
/// the card says the chart needs the server.
struct DiveDetailProfileCard: View {
  let diveUUID: UUID
  let profile: DiveDetailContent.Profile
  var fromCopy = false

  var body: some View {
    SectionCard(title: "Dive Profile", icon: .chartLine) {
      DiveProfileChartView(
        diveUUID: diveUUID, recordings: profile.recordings, cylinderLabels: profile.cylinderLabels)
      if fromCopy {
        Label(OfflineText.profileNeedsServer, systemImage: "wifi.slash")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      ForEach(profile.notes, id: \.self) { note in
        Text(note)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }
}

#Preview {
  ScrollView {
    if let profile = DivePreviewData.content.profile {
      DiveDetailProfileCard(diveUUID: DivePreviewData.diveUUID, profile: profile)
        .padding()
    }
  }
  .background(Color.pageBackground)
}
