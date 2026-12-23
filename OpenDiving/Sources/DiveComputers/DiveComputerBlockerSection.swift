import OpenDivingKit
import SwiftUI

/// Why nothing can be downloaded now, with the way to the app's settings where the phone keeps
/// Bluetooth from it.
struct DiveComputerBlockerSection: View {
  let model: DiveComputerModel

  var body: some View {
    if let blocker = model.blocker {
      Section {
        Text(blocker)
        if model.availability == .refused {
          Button(DiveComputerText.openSettings) {
            if let url = URL(string: UIApplication.openSettingsURLString) {
              UIApplication.shared.open(url)
            }
          }
          .accentRow()
        }
      }
    }
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  let engine = DiveComputerEngine(
    session: session, makeLink: { LibDCDiveComputerLink(manager: nil, defaults: .standard) },
    generator: DiveComputerView.generator)
  List {
    DiveComputerBlockerSection(model: DiveComputerModel(engine: engine))
  }
}
