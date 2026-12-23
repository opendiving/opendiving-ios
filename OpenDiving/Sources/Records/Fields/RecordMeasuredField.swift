import OpenDivingKit
import SwiftUI

/// A measured number as the web's unit input takes it, on one line as the dive form draws it:
/// typed in `units`, kept metric, with the unit after the box — or, where the web offers one, the
/// toggle that flips it. Text that is not a number keeps its sentence under the box and its key in
/// `unreadable`, which holds the save back.
struct RecordMeasuredField: View {
  let label: String
  let key: String
  let measure: Measure
  let units: UnitSystem
  /// The example the placeholder shows, metric.
  var example: Double?
  @Binding var value: Double?
  @Binding var unreadable: Set<String>
  var message: String?
  var onToggle: (() -> Void)?
  /// The decimal keypad has no minus key, so a box that takes a negative — an altitude below
  /// sea level — gets the punctuation keyboard.
  var allowsNegative = false

  @State private var text = ""
  @State private var entryMessage: String?
  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      InlineField(label, focus: $focused) {
        TextField(label, text: $text, prompt: prompt)
          .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
          .labelsHidden()
          .focused($focused)
      } trailing: {
        if let onToggle {
          EntryUnitToggle(measure: measure, current: units, onToggle: onToggle)
        } else {
          Text(measure.label(units)).foregroundStyle(.secondary)
        }
      }
      FieldMessage(entryMessage ?? message)
    }
    .onAppear { text = shown }
    .onChange(of: units) { text = shown }
    // A value set from outside the box, a preset's rating, shows in it; one the box just
    // committed stays as typed until the box is left.
    .onChange(of: value) { _, new in
      if measure.entered(text, units) != .success(new) { text = shown }
    }
    .onChange(of: focused) { _, now in
      if !now, entryMessage == nil { text = shown }
    }
    .onChange(of: text) { commit() }
  }

  /// The stored value in the box's units, rounded for reading.
  private var shown: String { measure.entryText(value, units) }

  private var prompt: Text? {
    example.map { Text("e.g. \(NumberText.plain(measure.toDisplay($0, units).rounded()))") }
  }

  private func commit() {
    switch measure.entered(text, units) {
    case .success(let metric):
      entryMessage = nil
      unreadable.remove(key)
      // Text the box was given rather than typed reads as the value already does: storing what it
      // rounds to would change a record nobody edited.
      if text != shown { value = metric }
    case .failure(let failure):
      entryMessage = failure.message
      unreadable.insert(key)
    }
  }
}

#Preview {
  @Previewable @State var depth: Double? = 12
  @Previewable @State var unreadable: Set<String> = []
  Form {
    RecordMeasuredField(
      label: "Depth from", key: "depth_from", measure: .depth, units: .imperial, example: 5,
      value: $depth, unreadable: $unreadable, onToggle: {})
  }
}
