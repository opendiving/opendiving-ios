import OpenDivingKit
import SwiftUI
import UIKit

/// One stored side of a card (`CertificationCardImage`): its picture, kept once shown; a PDF as
/// a labelled file, never drawn.
struct CertificationSideView: View {
  let certificationUUID: UUID
  let file: CertificationFileInfo
  var label = ""

  @Environment(Session.self) private var session
  @State private var image: UIImage?
  @State private var failed = false

  var body: some View {
    if file.contentType == CertificationCardEdits.pdfContentType {
      CertificationCardFrame {
        CertificationFileMark(icon: .fileText, text: "PDF")
      }
    } else {
      CertificationCardFrame {
        if let image {
          Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .accessibilityLabel(label)
        } else if failed {
          CertificationFileMark(icon: .imageOff, text: "Couldn't load image")
        } else {
          BubbleSpinner()
        }
      }
      .task(id: file) { await load(file) }
    }
  }

  private func load(_ file: CertificationFileInfo) async {
    failed = false
    let bytes = await CertificationCardImages.bytes(
      of: certificationUUID, file, session: session)
    image = bytes.flatMap(UIImage.init(data:))
    failed = image == nil
  }
}

/// An icon and a word where a card has no picture to draw.
struct CertificationFileMark: View {
  let icon: OpenDivingKit.Icon
  let text: String

  var body: some View {
    VStack(spacing: 4) {
      Image(icon)
        .accessibilityHidden(true)
      Text(text)
        .font(.caption)
        .multilineTextAlignment(.center)
    }
    .foregroundStyle(.secondary)
    .padding(.horizontal, 8)
  }
}

#Preview {
  CertificationSideView(
    certificationUUID: UUID(),
    file: try! APICoding.decoder().decode(
      CertificationFileInfo.self,
      from: Data(
        """
        {"uuid": "01a0a521-28c5-7e34-a572-4d7324f5033b", "side": "front",
         "content_type": "application/pdf", "byte_size": 52000,
         "original_filename": "card.pdf", "updated_at": null}
        """.utf8))
  )
  .padding()
  .environment(Session.stub(transport: StubTransport(routes: [:])))
}
