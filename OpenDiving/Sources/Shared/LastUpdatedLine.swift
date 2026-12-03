import OpenDivingKit
import SwiftUI

/// Above what a list or a page shows from the phone's copy: when that copy was fetched, for as long
/// as its model's `lastUpdated` gives it — never while the first read behind the copy is on its way
/// with a route, so one that lands does not flash it.
struct LastUpdatedLine: View {
  let date: Date

  var body: some View {
    Label(OfflineText.lastUpdated(date), systemImage: "clock.arrow.circlepath")
      .font(.footnote)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

#Preview {
  LastUpdatedLine(date: Date(timeIntervalSinceNow: -3600))
    .padding()
}
