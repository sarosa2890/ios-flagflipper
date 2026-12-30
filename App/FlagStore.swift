import Combine
import Foundation

@MainActor
final class FlagStore: ObservableObject {
  @Published private(set) var records: [FlagRecord] = []
  @Published private(set) var message = "Loading the feature flag catalog…"
  @Published private(set) var liveDomainCount = 0
  @Published private(set) var isBusy = false
  @Published private(set) var needsOwnershipRepair = false

  private var snapshots: [String: Data] = [:]
  private(set) var overrides: [FlagID: OverrideState] = [:]
  private(set) var overridesLoaded = false

  private var refreshInFlight = false
  private var refreshQueued = false
  private var pendingMessage: String?

  private struct RefreshOutcome {
    let records: [FlagRecord]
    let liveDomainCount: Int
    let domainCount: Int
    let snapshots: [String: Data]
    let overrides: [FlagID: OverrideState]
    let overridesLoaded: Bool
    let skippedDomains: [String]
    let canReadOverrides: Bool
    let needsOwnershipRepair: Bool
  }

  private struct RefreshContext {
    let canReadOverrides: Bool
    let isSupported: Bool
    let unsupportedReason: String?
  }

  func refresh() {
    guard !isBusy else { return }
    guard !refreshInFlight else {
      refreshQueued = true
      return
    }
    refreshInFlight = true

    let canReadOverrides = AccessController.shared.isReady && DeviceGate.isSupported
    let context = RefreshContext(
      canReadOverrides: canReadOverrides,
      isSupported: DeviceGate.isSupported,
      unsupportedReason: DeviceGate.unsupportedReason)

    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result<RefreshOutcome, Error> {
        try Self.loadOutcome(canReadOverrides: canReadOverrides)
      }
      DispatchQueue.main.async { [weak self] in
        self?.finishRefresh(result, context: context)
      }
    }
  }

  private nonisolated static func loadOutcome(
    canReadOverrides: Bool
  ) throws -> RefreshOutcome {
    let (definitions, liveCount) = FlagCatalog.load()
    let readResult = canReadOverrides
      ? try FlagStorage.readOverrides()
      : OverrideReadResult(files: [:], skippedDomains: [])
    var parsedOverrides: [String: [String: [String: Any]]] = [:]
    for (domain, data) in readResult.files {
      parsedOverrides[domain] = try FlagCatalog.parseDomain(data)
    }
    let allDomains = Set(definitions.keys).union(parsedOverrides.keys)
    var result: [FlagRecord] = []
    for domain in allDomains.sorted() {
      let source = definitions[domain] ?? [:]
      let overrides = parsedOverrides[domain] ?? [:]
      for name in Set(source.keys).union(overrides.keys).sorted() {
        let sourceFields = source[name] ?? [:]
        let overrideFields = overrides[name] ?? [:]
        let state: OverrideState
        if !canReadOverrides { state = .unread }
        else if let value = FlagCatalog.bool(overrideFields["Enabled"]) {
          state = value ? .on : .off
        } else { state = .inherited }
        result.append(FlagRecord(
          key: FlagID(domain: domain, name: name),
          defaultEnabled: FlagCatalog.bool(sourceFields["Enabled"]),
          developmentPhase: sourceFields["DevelopmentPhase"] as? String,
          override: state,
          isDefinedBySystem: source[name] != nil))
      }
    }
    let overrides = Dictionary(
      uniqueKeysWithValues: result.map { ($0.key, $0.override) })
    return RefreshOutcome(
      records: result,
      liveDomainCount: liveCount,
      domainCount: allDomains.count,
      snapshots: readResult.files,
      overrides: overrides,
      overridesLoaded: canReadOverrides,
      skippedDomains: readResult.skippedDomains,
      canReadOverrides: canReadOverrides,
      needsOwnershipRepair: FlagStorage.hasOwnershipReceipts)
  }

  private func finishRefresh(
    _ result: Result<RefreshOutcome, Error>, context: RefreshContext
  ) {
    refreshInFlight = false
    if refreshQueued {
      refreshQueued = false
      refresh()
      return
    }
    let pending = pendingMessage
    pendingMessage = nil
    switch result {
    case .success(let outcome):
      snapshots = outcome.snapshots
      overrides = outcome.overrides
      overridesLoaded = outcome.overridesLoaded
      records = outcome.records
      liveDomainCount = outcome.liveDomainCount
      needsOwnershipRepair = outcome.needsOwnershipRepair
      if let pending {
        message = pending
      } else if !context.isSupported {
        message = context.unsupportedReason ?? "This device is not supported."
      } else if outcome.needsOwnershipRepair {
        message = "A directory ownership receipt needs repair before any flag can change."
      } else if !context.canReadOverrides {
        message = "Catalog loaded. Prepare access to read and change overrides."
      } else if !outcome.skippedDomains.isEmpty {
        message = "\(outcome.records.count) flags across \(outcome.domainCount) domains. Skipped unreadable override file(s): \(outcome.skippedDomains.joined(separator: ", "))."
      } else {
        message = "\(outcome.records.count) flags across \(outcome.domainCount) domains. Restart affected apps or the device after changing a flag."
      }
    case .failure(let error):
      snapshots = [:]
      overrides = [:]
      overridesLoaded = false
      records = []
      liveDomainCount = 0
      needsOwnershipRepair = FlagStorage.hasOwnershipReceipts
      let failure = "Refresh failed: \(error.localizedDescription)"
      message = pending.map { "\($0) \(failure)" } ?? failure
    }
  }

  private func refreshAfterMutation(_ text: String) {
    pendingMessage = text
    refresh()
  }

  func set(_ id: FlagID, enabled: Bool?) {
    guard !isBusy else { return }
    guard AccessController.shared.isReady else {
      message = "Prepare access first"
      return
    }
    guard records.contains(where: { $0.key == id }) else {
      message = "Flag is not in the current catalog"
      return
    }
    let expected = snapshots[id.domain]
    let domain = id.domain
    let name = id.name
    isBusy = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try FlagStorage.update(id, expected: expected, enabled: enabled) }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.isBusy = false
        switch result {
        case .success:
          self.refreshAfterMutation(
            "\(domain)/\(name): \(enabled.map { $0 ? "forced on" : "forced off" } ?? "using default").")
        case .failure(let error):
          self.refreshAfterMutation("Change failed: \(error.localizedDescription)")
        }
      }
    }
  }

  @discardableResult
  func addCustomFlag(domain: String, name: String, enabled: Bool) -> Bool {
    guard !isBusy else { return false }
    guard AccessController.shared.isReady else {
      message = "Prepare access before adding a custom flag."
      return false
    }
    guard !FlagStorage.hasOwnershipReceipts else {
      message = "Repair directory ownership before adding a custom flag."
      return false
    }
    guard FlagCatalog.validComponent(domain) else {
      message = "Invalid domain. Use letters, digits, '.', '-', or '_' (max 200 characters)."
      return false
    }
    guard FlagCatalog.validFlagName(name) else {
      message = "Invalid flag name (max 512 characters, no control characters)."
      return false
    }
    let id = FlagID(domain: domain, name: name)
    guard !records.contains(where: { $0.key == id }) else {
      message = "\(domain)/\(name) is already in the list."
      return false
    }
    let expected = snapshots[domain]
    isBusy = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result {
        try FlagStorage.update(id, expected: expected, enabled: enabled)
      }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.isBusy = false
        switch result {
        case .success:
          self.refreshAfterMutation(
            "Custom flag \(domain)/\(name): \(enabled ? "forced on" : "forced off").")
        case .failure(let error):
          self.refreshAfterMutation("Add failed: \(error.localizedDescription)")
        }
      }
    }
    return true
  }

  func applyPreset(_ preset: FlagPreset, reviewed: PresetPlan) {
    guard !isBusy else { return }
    guard overridesLoaded, reviewed == preset.plan(for: overrides) else {
      message = "Overrides changed. Refresh and review the preset again."
      return
    }
    guard !reviewed.isEmpty else { return }
    let changes = reviewed.force.map { FlagStorageChange(id: $0.id, enabled: $0.enabled) }
      + reviewed.restore.map { FlagStorageChange(id: $0.id, enabled: nil) }
    writePreset(title: preset.title, changes: changes)
  }

  func restoreDefaults(title: String, entries: [FlagPresetEntry]) {
    guard !entries.isEmpty, entries.allSatisfy({ $0.matches(overrides) }) else {
      message = "Overrides changed. Refresh and review the list again."
      return
    }
    writePreset(
      title: title,
      changes: entries.map {
        FlagStorageChange(id: $0.id, enabled: nil)
      })
  }

  private func writePreset(title: String, changes: [FlagStorageChange]) {
    guard !isBusy else { return }
    guard AccessController.shared.isReady, overridesLoaded else {
      message = "Read the current overrides before changing a preset."
      return
    }
    guard !FlagStorage.hasOwnershipReceipts else {
      message = "Repair directory ownership before applying a preset."
      return
    }
    let expected = snapshots
    isBusy = true
    message = "Updating \(title)…"
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try FlagStorage.updateMany(changes, expected: expected) }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.isBusy = false
        switch result {
        case .success(let summary):
          if summary.changedFlags == 0 {
            self.refreshAfterMutation("\(title): all flags already matched.")
          } else {
            self.refreshAfterMutation(
              "\(title): \(summary.changedFlags) flag(s) in \(summary.changedDomains) domain(s) updated. Restart affected apps or reboot.")
          }
        case .failure(let error):
          self.refreshAfterMutation(
            "Preset failed: \(error.localizedDescription) Review the current values before retrying.")
        }
      }
    }
  }

  func repairOwnership() {
    guard !isBusy else { return }
    guard AccessController.shared.isReady else {
      message = "Prepare access before repairing ownership."
      return
    }
    isBusy = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try FlagStorage.repairOwnership() }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.isBusy = false
        switch result {
        case .success:
          self.refreshAfterMutation("Directory ownership restored.")
        case .failure(let error):
          self.refreshAfterMutation("Ownership repair failed: \(error.localizedDescription)")
        }
      }
    }
  }
}
