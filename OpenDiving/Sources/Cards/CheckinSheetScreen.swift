import OpenDivingKit
import SwiftUI

/// The profile's *Cards* → *Dive center check-in*: the check-in sheet a dive centre's desk reads,
/// read again on every visit and on a pull. The profile keeps the model and the decoded pictures,
/// so the page opens on the sheet the last visit left.
struct CheckinSheetScreen: View {
  let model: CheckinSheetModel
  let pictures: PictureCache

  static let title = "Dive center check-in"

  var body: some View {
    Group {
      if model.sheet != nil {
        ScrollView {
          CheckinSheetView(model: model, pictures: pictures)
            .padding()
        }
        .bubbleRefreshable { await model.refresh() }
      } else {
        CheckinSheetView(model: model, pictures: pictures)
      }
    }
    .background(Color.pageBackground)
    .navigationTitle(Self.title)
    .navigationBarTitleDisplayMode(.inline)
    .task {
      model.load()
      await model.refresh()
      await model.followRoute()
    }
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  NavigationStack {
    CheckinSheetScreen(model: CheckinSheetModel(session: session), pictures: PictureCache())
  }
  .environment(session)
}
