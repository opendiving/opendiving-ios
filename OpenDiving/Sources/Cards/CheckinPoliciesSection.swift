import OpenDivingKit
import SwiftUI

/// *Dive Insurance*: the policies in the diver's order, each a row that drags to a new place and
/// swipes away.
struct CheckinPoliciesSection: View {
  @Bindable var model: CheckinDetailsModel

  var body: some View {
    let policies = model.draft.insurancePolicies
    CheckinGroupSection(model: model, group: .insurance) {
      SortableRows(
        items: $model.draft.insurancePolicies, identity: \.id,
        title: { $0.provider.isEmpty ? "Policy" : $0.provider },
        row: { _, policy in row(policy.id, movable: policies.count > 1) })
      if model.canAddRow(to: .insurance) {
        Button("Add a policy") { model.draft.insurancePolicies.append(.init()) }
          .accentRow()
      }
    }
  }

  private func row(_ id: UUID, movable: Bool) -> some View {
    let policy = binding(id)
    return VStack(alignment: .leading, spacing: 12) {
      InlineTextField(
        title: "Provider", placeholder: "DAN Europe, DiveAssure…", text: policy.provider,
        error: model.problems[.policyProvider(id)])
      Divider()
      InlineTextField(
        title: "Policy number", placeholder: "", text: policy.number,
        error: model.problems[.policyNumber(id)], verbatim: true)
      Divider()
      CalendarDateField(label: "Expires on", date: policy.expiresOn)
      Divider()
      HStack {
        Button("Remove") { model.draft.insurancePolicies.removeAll { $0.id == id } }
          .dangerRow()
          .buttonStyle(.borderless)
          .accessibilityLabel(
            "Remove \(policy.wrappedValue.provider.isEmpty ? "policy" : policy.wrappedValue.provider)"
          )
        Spacer()
        if movable { DragHandle() }
      }
    }
    .padding(.vertical, 4)
  }

  /// By identity, as the rows may have moved since the row drew.
  private func binding(_ id: UUID) -> Binding<CheckinDetailsDraft.Policy> {
    Binding(
      get: { model.draft.insurancePolicies.first { $0.id == id } ?? .init(id: id) },
      set: { policy in
        guard let index = model.draft.insurancePolicies.firstIndex(where: { $0.id == id })
        else { return }
        model.draft.insurancePolicies[index] = policy
      })
  }
}

#Preview {
  let session = Session.stub(transport: StubTransport(routes: [:]))
  Form {
    CheckinPoliciesSection(model: CheckinDetailsModel(session: session))
  }
  .environment(session)
}
