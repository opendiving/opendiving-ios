import OpenDivingKit
import SwiftUI

/// What the checked dives become: the dive they merge into, each dive at its real place on one time
/// axis, a lane per computer, and the figures they add up to.
struct DiveMergePreviewView: View {
  let preview: DiveMergePreview

  private static let laneHeight: CGFloat = 40

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(preview.headline)
        .font(.headline)
      VStack(alignment: .leading, spacing: 6) {
        ForEach(preview.lanes) { lane in
          VStack(alignment: .leading, spacing: 2) {
            if preview.labelsLanes {
              Text(lane.device)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            LaneView(blocks: lane.blocks)
              .frame(height: Self.laneHeight)
          }
        }
        HStack {
          Text(preview.startClock)
          Spacer()
          Text(preview.endClock)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .monospacedDigit()
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(preview.accessibilityLabel)
      if let facts = preview.facts {
        Text(facts)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 4)
  }

  /// One computer's dives hanging from the surface, each the lane's full depth with its curve on
  /// the depth scale every lane shares.
  private struct LaneView: View {
    let blocks: [DiveMergePreview.Block]

    var body: some View {
      GeometryReader { geometry in
        let size = geometry.size
        ZStack(alignment: .topLeading) {
          Rectangle()
            .fill(Color.secondary.opacity(0.4))
            .frame(height: 1)
          ForEach(blocks) { block in
            let shape = UnevenRoundedRectangle(bottomLeadingRadius: 2, bottomTrailingRadius: 2)
            shape
              .fill(Color.brandTeal.opacity(0.15))
              .overlay {
                if !block.outline.isEmpty {
                  DiveSilhouetteView(depths: block.outline, color: .brandTeal)
                }
              }
              .clipShape(shape)
              .frame(width: max(block.width * size.width, 1), height: size.height)
              .offset(x: block.start * size.width)
          }
        }
      }
    }
  }
}

#Preview {
  if let model = DiveMergeModel(
    session: DivePreviewData.session, candidates: DivePreviewData.mergeCandidates,
    diveUUID: DivePreviewData.diveUUID)
  {
    Form { DiveMergePreviewView(preview: model.preview) }
  }
}
