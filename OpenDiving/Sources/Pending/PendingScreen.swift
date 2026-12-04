import OpenDivingKit
import SwiftUI

/// *Sync*, a row of Settings: everything the phone holds that the server does not have yet, item
/// by item, with what the server last said about each and the way out of each: the writes
/// waiting, what this build cannot read, what is done but said once, the files waiting to import
/// and the downloads waiting to upload, each with where it stands. A dive draft is the dive
/// form's alone, and its writes show here only once one fails.
///
/// Signed in it opens on the phone being offline, while it is, and ends in *Sync now*, which sends
/// the writes and the downloads and leaves the files to *Upload* on the Import screen, over when
/// the account last synced. Signed out — a sheet off the email screen, over the stores of the
/// account last loaded here — it says that signing in syncs.
struct PendingScreen: View {
  @Environment(Session.self) private var session
  @Environment(OutboxModel.self) private var outbox
  @Environment(InboxModel.self) private var inbox
  @Environment(DiveComputerEngine.self) private var engine: DiveComputerEngine?

  @State private var route: PendingRoute?
  @State private var sheet: PendingSheet?
  @State private var discarding: OutboxItem?
  @State private var discardingUnreadable: String?
  @State private var removingDownload: WaitingDownload?

  private var signedIn: Bool {
    if case .signedIn = session.state { true } else { false }
  }

  private var isEmpty: Bool {
    outbox.listedItems.isEmpty && outbox.unreadable.isEmpty
      && outbox.notices.isEmpty && inbox.files.isEmpty && downloadRows.isEmpty
  }

  private var downloadRows: [WaitingDownload] {
    engine.map {
      WaitingDownload.rows(archives: $0.archives, held: $0.held, lastTries: $0.lastTries)
    } ?? []
  }

  private var isSyncing: Bool { outbox.isFlushing || engine?.isUploading == true }

  var body: some View {
    List {
      if !signedIn {
        Section {
        } footer: {
          VStack(alignment: .leading, spacing: 4) {
            Text(PendingText.signInToSync).font(.footnote.weight(.semibold))
            Text(PendingText.signInToSyncDetail)
          }
        }
      } else if !session.hasRoute {
        Section {
        } footer: {
          VStack(alignment: .leading, spacing: 4) {
            Label(PendingText.offline, systemImage: "wifi.slash")
              .font(.footnote.weight(.semibold))
            Text(PendingText.offlineDetail)
          }
        }
      }
      if isEmpty {
        Section {
          Text("Nothing is waiting to sync.")
            .foregroundStyle(.secondary)
        }
      }
      waiting
      unreadable
      notices
      files
      downloads
      if signedIn {
        Section {
          Button {
            outbox.syncNow()
            engine?.upload()
          } label: {
            if isSyncing {
              HStack {
                BubbleSpinner()
                Text("Syncing…")
              }
            } else {
              Text(PendingText.syncNow)
            }
          }
          .accentRow()
          .disabled(isSyncing)
        } footer: {
          Text(PendingText.lastSynced(outbox.lastSynced))
        }
      }
    }
    .navigationTitle(PendingText.title)
    .navigationDestination(item: $route) { $0.destination }
    .sheet(item: $sheet) { sheet in
      sheet.view { _ in self.sheet = nil }
    }
    .confirmationDialog(
      discarding.map { "Discard \(title(of: $0))?" } ?? "",
      isPresented: Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } }),
      titleVisibility: .visible, presenting: discarding
    ) { item in
      Button("Discard", role: .destructive) { outbox.discard(item.id) }
    } message: { item in
      Text(Self.discardMessage(item, outbox))
    }
    .confirmationDialog(
      "Discard what another version of the app saved?",
      isPresented: Binding(
        get: { discardingUnreadable != nil }, set: { if !$0 { discardingUnreadable = nil } }),
      titleVisibility: .visible, presenting: discardingUnreadable
    ) { name in
      Button("Discard", role: .destructive) { outbox.discardUnreadable(name) }
    } message: { _ in
      Text(PendingText.unreadableDiscard)
    }
  }

  // MARK: - Sections

  @ViewBuilder private var waiting: some View {
    if !outbox.listedItems.isEmpty {
      Section("Waiting to Sync") {
        ForEach(outbox.listedItems) { item in
          PendingItemRow(
            item: item, title: title(of: item),
            heldBehind: outbox.heldBehind(item).map { title(of: $0) },
            open: { route = .changes(item.id) },
            edit: Self.edit(item).map { edit in { open(edit) } },
            discard: item.isDiscardable ? { discarding = item } : nil)
        }
      }
    }
  }

  @ViewBuilder private var unreadable: some View {
    if !outbox.unreadable.isEmpty {
      Section {
        ForEach(outbox.unreadable, id: \.self) { name in
          Text(OutboxText.unreadableItem)
            .pendingRow(trailing: .discard { discardingUnreadable = name })
        }
      }
    }
  }

  @ViewBuilder private var notices: some View {
    if !outbox.notices.isEmpty {
      Section {
        ForEach(outbox.notices) { notice in
          HStack(alignment: .firstTextBaseline) {
            Text(notice.sentence)
            Spacer()
            Button("Dismiss") { outbox.dismiss(notice) }
              .accentRow()
              .buttonStyle(.borderless)
          }
        }
      }
    }
  }

  @ViewBuilder private var files: some View {
    if !inbox.files.isEmpty {
      Section {
        ForEach(inbox.files) { file in
          let stage = inbox.stage(of: file)
          VStack(alignment: .leading, spacing: 2) {
            Label {
              Text(file.filename)
            } icon: {
              Image(systemName: "doc").accentRow()
            }
            Text(PendingText.fileStage(stage))
              .font(.caption)
              .foregroundStyle(stage.isRefused ? Color.danger : Color.secondary)
          }
        }
        if signedIn {
          Button(PendingText.openImport, systemImage: "square.and.arrow.down") {
            route = .importFiles
          }
          .accentRow()
        }
      } header: {
        Text(PendingText.filesHeader)
      } footer: {
        if let footer = Self.filesFooter(inbox) {
          Text(footer)
        }
      }
    }
  }

  /// Each download that waits, with *Upload* where the server refused it and *Remove* for any
  /// archive, after the warning that its dives are not taken again by themselves: a swipe right
  /// and a swipe left, and the row's menu.
  @ViewBuilder private var downloads: some View {
    if !downloadRows.isEmpty {
      Section {
        ForEach(downloadRows) { row in
          VStack(alignment: .leading, spacing: 6) {
            Label(row: row.title, icon: .diveComputer)
            Text(row.stage)
              .font(.caption)
              .foregroundStyle(row.refused ? Color.danger : Color.secondary)
            if let lastTry = row.lastTry {
              Text(lastTry)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
          .pendingRow(leading: upload(row), trailing: remove(row))
        }
      } header: {
        Text(DiveComputerText.screenTitle)
      }
      .confirmationDialog(
        "Remove \(removingDownload?.title ?? "")?",
        isPresented: Binding(
          get: { removingDownload != nil }, set: { if !$0 { removingDownload = nil } }),
        titleVisibility: .visible, presenting: removingDownload
      ) { row in
        Button("Remove", role: .destructive) {
          if let archive = row.archive { engine?.remove(archive) }
        }
      } message: { row in
        Text(DiveComputerText.removeDownloadWarning(record: row.archive?.record))
      }
    }
  }

  private func upload(_ row: WaitingDownload) -> RowSwipeAction? {
    guard let archive = row.archive, archive.refusal != nil, signedIn else { return nil }
    return RowSwipeAction(
      title: "Upload", image: Image(systemName: "arrow.up"), fill: .brandTeal
    ) { engine?.sendAgain(archive) }
  }

  private func remove(_ row: WaitingDownload) -> RowSwipeAction? {
    guard row.archive != nil else { return nil }
    return RowSwipeAction(
      title: "Remove", image: Image(systemName: "trash"), fill: .dangerFill
    ) { removingDownload = row }
  }

  /// Beneath the files: why they cannot go as one import.
  static func filesFooter(_ inbox: InboxModel) -> String? { inbox.selectionRefusal }

  // MARK: - Editing and discarding

  private func title(of item: OutboxItem) -> String {
    Self.title(of: item, outbox)
  }

  static func title(of item: OutboxItem, _ outbox: OutboxModel) -> String {
    PendingText.title(of: item) { outbox.cachedDive($0) }
  }

  /// What *Edit* opens on `item`, when it offers one: a dive opens the form on the item, a
  /// draft's own write the draft, and a record its sheet.
  static func edit(_ item: OutboxItem) -> PendingEdit? {
    guard item.isEditable else { return nil }
    switch item.operation {
    case .createDive, .updateDive, .logDive:
      return .form(.failed(item.id))
    case .updateDiveSite(let ref, _):
      return ref.serverUUID.map { .diveSite(.failed(item: item.id, record: $0)) }
    case .updateTrip(let ref, _):
      return ref.serverUUID.map { .trip(.failed(item: item.id, record: $0)) }
    case .updatePerson(let ref, _):
      return ref.serverUUID.map { .route(.person(.failed(item: item.id, record: $0))) }
    case .updateCourse(let ref, _):
      return ref.serverUUID.map { .route(.course(.failed(item: item.id, record: $0))) }
    case .updateContact(let ref, _):
      return ref.serverUUID.map { .route(.contact(.failed(item: item.id, record: $0))) }
    case .updateGearItem(let ref, _):
      return ref.serverUUID.map { .route(.gearItem(.failed(item: item.id, record: $0))) }
    // A refused card image reopens its certification's form, where the side is picked again.
    case .updateCertification(let ref, _), .putCertificationFile(let ref, _):
      return ref.serverUUID.map {
        .route(.certification(.failed(item: item.id, record: $0), failedItem: nil))
      }
    case .updateServiceSchedule(let ref, let gearItem, _):
      return ref.serverUUID.map {
        .route(
          .serviceSchedule(
            gearItem: gearItem, .failed(item: item.id, record: $0), failedItem: nil))
      }
    case .updateServiceRecord(let ref, let gearItem, _):
      return ref.serverUUID.map {
        .route(
          .serviceRecord(gearItem: gearItem, .failed(item: item.id, record: $0), failedItem: nil))
      }
    case .createCertification:
      return .route(.certification(.create, failedItem: item.id))
    case .createServiceSchedule(let body):
      return .route(.serviceSchedule(gearItem: body.gearItem, .create, failedItem: item.id))
    case .createServiceRecord(let body):
      return .route(.serviceRecord(gearItem: body.gearItem, .create, failedItem: item.id))
    case .deleteDive, .deleteDiveSite, .saveDiveSite, .deletePerson, .disconnectPerson,
      .deleteTrip, .deleteCourse, .deleteContact, .deleteGearItem, .deleteGearSet,
      .deleteServiceSchedule, .deleteServiceRecord, .deleteCertification,
      .deleteCertificationFile:
      return nil
    case .createDiveDraft, .updateDiveDraft, .deleteDiveDraft:
      return (item.creates ?? item.operation.target).map { .form(.draft($0)) }
    case .createDiveSite: return .sheet(.diveSite(item.id))
    case .createPerson: return .sheet(.person(item.id))
    case .createTrip: return .sheet(.trip(item.id))
    case .createCourse: return .sheet(.course(item.id))
    case .createContact: return .sheet(.contact(item.id))
    case .createGearItem: return .sheet(.gearItem(item.id))
    case .createGearSet(let body):
      return .sheet(.gearSet(item.id, items: body.gearItems, weight: body.weight))
    case .updateGearSet(_, let body):
      let weight: Double? = if case .value(let weight) = body.weight { weight } else { nil }
      return .sheet(.gearSet(item.id, items: body.gearItems ?? [], weight: weight))
    }
  }

  private func open(_ edit: PendingEdit) {
    route = edit.route
    sheet = edit.sheet
  }

  /// What discarding `item` takes with it, or lets go on without it.
  static func discardMessage(_ item: OutboxItem, _ outbox: OutboxModel) -> String {
    let effects = outbox.discardEffects(item.id)
    let logged = effects.withdrawn.filter {
      if case .logDive = $0.operation { true } else { false }
    }
    let withdrawn = effects.withdrawn.filter { !logged.contains($0) }
    let title = { title(of: $0, outbox) }
    return PendingText.discardMessage(
      released: effects.released.map(title), withdrawn: withdrawn.map(title),
      logged: logged.map(title))
  }
}

/// Where the pending screen pushes.
enum PendingRoute: Hashable {
  case form(DiveFormMode)
  case trip(RecordFormMode<TripRead>)
  case diveSite(RecordFormMode<DiveSiteRead>)
  case person(RecordFormMode<PersonRead>)
  case course(RecordFormMode<CourseRead>)
  case contact(RecordFormMode<ContactRead>)
  case gearItem(RecordFormMode<GearItemRead>)
  /// `failedItem` is a refused create to reopen, with `.create`.
  case certification(RecordFormMode<CertificationRead>, failedItem: UUID?)
  case serviceSchedule(gearItem: RecordRef, RecordFormMode<UUID>, failedItem: UUID?)
  case serviceRecord(gearItem: RecordRef, RecordFormMode<UUID>, failedItem: UUID?)
  case importFiles
  /// What a queued write sends, by the item's id.
  case changes(UUID)
}

extension PendingRoute {
  @ViewBuilder var destination: some View {
    switch self {
    case .form(let mode): DiveFormView(mode: mode)
    case .trip(let mode): TripFormView(mode: mode)
    case .diveSite(let mode): DiveSiteFormView(mode: mode)
    case .person(let mode): PersonFormView(mode: mode)
    case .course(let mode): CourseFormView(mode: mode)
    case .contact(let mode): ContactFormView(mode: mode)
    case .gearItem(let mode): GearItemFormView(mode: mode)
    case .certification(let mode, let failedItem):
      CertificationFormView(mode: mode, failedItem: failedItem)
    case .serviceSchedule(let gearItem, let mode, let failedItem):
      ServiceScheduleFormView(gearItem: gearItem, mode: mode, failedItem: failedItem)
    case .serviceRecord(let gearItem, let mode, let failedItem):
      ServiceRecordFormView(gearItem: gearItem, mode: mode, failedItem: failedItem)
    case .importFiles: ImportView()
    case .changes(let id): QueuedWriteChangesScreen(itemID: id)
    }
  }
}

/// What *Edit* on a queued write opens.
enum PendingEdit: Hashable {
  case form(DiveFormMode)
  case trip(RecordFormMode<TripRead>)
  case diveSite(RecordFormMode<DiveSiteRead>)
  /// One of More's record forms.
  case route(PendingRoute)
  case sheet(PendingSheet)
}

extension PendingEdit {
  /// The page it pushes; nil for a sheet.
  var route: PendingRoute? {
    switch self {
    case .form(let mode): .form(mode)
    case .trip(let mode): .trip(mode)
    case .diveSite(let mode): .diveSite(mode)
    case .route(let target): target
    case .sheet: nil
    }
  }

  var sheet: PendingSheet? {
    if case .sheet(let target) = self { target } else { nil }
  }
}

/// The record sheet an *Edit* opens on a queued create, by the item's id.
enum PendingSheet: Hashable, Identifiable {
  case diveSite(UUID)
  case person(UUID)
  case trip(UUID)
  case course(UUID)
  case contact(UUID)
  case gearItem(UUID)
  case gearSet(UUID, items: [RecordRef], weight: Double?)

  var id: UUID {
    switch self {
    case .diveSite(let id), .person(let id), .trip(let id), .course(let id), .contact(let id),
      .gearItem(let id), .gearSet(let id, _, _):
      id
    }
  }
}

extension PendingSheet {
  /// The sheet, which calls `done` once the record is saved.
  @ViewBuilder func view(done: @escaping (RecordRef) -> Void) -> some View {
    switch self {
    case .diveSite(let id): NewDiveSiteSheet(failedItem: id, onCreated: done)
    case .person(let id): NewPersonSheet(failedItem: id, onCreated: done)
    case .trip(let id): NewTripSheet(failedItem: id, onCreated: done)
    case .course(let id): NewCourseSheet(failedItem: id, onCreated: done)
    case .contact(let id): NewContactSheet(failedItem: id, onCreated: done)
    case .gearItem(let id): NewGearItemSheet(failedItem: id, onCreated: done)
    case .gearSet(let id, let items, let weight):
      SaveGearSetSheet(items: items, weight: weight, failedItem: id, onSaved: done)
    }
  }
}

/// One queued write: what it is, when it was queued, what the server last said or why it
/// failed, and what it waits behind. A tap opens what it sends; its *Edit* and *Discard*, where
/// it has them, are a swipe right and a swipe left, and the row's menu.
struct PendingItemRow: View {
  let item: OutboxItem
  let title: String
  let heldBehind: String?
  let open: () -> Void
  let edit: (() -> Void)?
  let discard: (() -> Void)?

  var body: some View {
    Button(action: open) {
      HStack(spacing: 12) {
        details
          .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .contentShape(.rect)
    }
    .buttonStyle(PlainRowButtonStyle())
    .pendingRow(
      leading: edit.map {
        RowSwipeAction(
          title: "Edit", image: Image(systemName: "pencil"), fill: .brandTeal, action: $0)
      },
      trailing: discard.map { .discard($0) })
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title)
        .foregroundStyle(Color.primary)
      Text(PendingText.queued(item.queuedAt))
        .font(.caption)
        .foregroundStyle(.secondary)
      Group {
        if item.state == .inFlight {
          Text("Sending…")
        }
        if let answer = item.lastAnswer {
          Text(answer.sentence)
        }
        if let dropped = PendingText.dropped(item) {
          Text(dropped)
        }
        if let heldBehind {
          Text(PendingText.heldBehind(heldBehind))
        }
      }
      .font(.footnote)
      .foregroundStyle(.secondary)
      if let failure = item.failure {
        Label(failure.message, systemImage: "exclamationmark.triangle")
          .font(.footnote)
          .foregroundStyle(Color.danger)
      }
    }
  }
}

extension RowSwipeAction {
  fileprivate static func discard(_ action: @escaping () -> Void) -> RowSwipeAction {
    RowSwipeAction(
      title: "Discard", image: Image(systemName: "trash"), fill: .dangerFill, action: action)
  }
}

extension View {
  /// A row of the screen's: `leading`, which sends or opens, under a swipe right and `trailing`,
  /// which takes the row away, under a swipe left, both in the row's menu too, where VoiceOver
  /// reaches them. It slides on the cell's own fill, so it draws the list's insets itself.
  fileprivate func pendingRow(leading: RowSwipeAction? = nil, trailing: RowSwipeAction? = nil)
    -> some View
  {
    frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(Color(.secondarySystemGroupedBackground))
      .contextMenu {
        if let leading {
          Button(action: leading.action) {
            Label {
              Text(leading.title)
            } icon: {
              leading.image
            }
          }
        }
        if let trailing {
          Button(role: .destructive, action: trailing.action) {
            Label {
              Text(trailing.title)
            } icon: {
              trailing.image
            }
          }
        }
      }
      // The gear service list's swipe rather than the list's own, which draws its buttons apart
      // from the row.
      .rowSwipeActions(
        leading: leading.map { [$0] } ?? [], trailing: trailing.map { [$0] } ?? []
      )
      .listRowInsets(EdgeInsets())
  }
}

#Preview {
  NavigationStack {
    PendingScreen()
  }
  .environment(DivePreviewData.session)
  .environment(OutboxModel(session: DivePreviewData.session))
  .environment(InboxModel(session: DivePreviewData.session))
}
