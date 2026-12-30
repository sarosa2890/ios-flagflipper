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

  func refresh() {
    guard !isBusy else { return }
    do {
      let (definitions, liveCount) = FlagCatalog.load()
      liveDomainCount = liveCount
      let canReadOverrides = AccessController.shared.isReady && DeviceGate.isSupported
      let overrideFiles = canReadOverrides ? try FlagStorage.readOverrides() : [:]
      var parsedOverrides: [String: [String: [String: Any]]] = [:]
      for (domain, data) in overrideFiles {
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
      snapshots = overrideFiles
      overrides = Dictionary(uniqueKeysWithValues: result.map { ($0.key, $0.override) })
      overridesLoaded = canReadOverrides
      records = result
      needsOwnershipRepair = FlagStorage.hasOwnershipReceipts
      if !DeviceGate.isSupported {
        message = DeviceGate.unsupportedReason ?? "This device is not supported."
      } else if needsOwnershipRepair {
        message = "A directory ownership receipt needs repair before any flag can change."
      } else if !canReadOverrides {
        message = "Catalog loaded. Prepare access to read and change overrides."
      } else {
        message = "\(result.count) flags across \(allDomains.count) domains. Restart affected apps or the device after changing a flag."
      }
    } catch {
      snapshots = [:]
      overrides = [:]
      overridesLoaded = false
      records = []
      message = "Refresh failed: \(error.localizedDescription)"
    }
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
        self.refresh()
        switch result {
        case .success:
          self.message = "\(domain)/\(name): \(enabled.map { $0 ? "forced on" : "forced off" } ?? "using default")."
        case .failure(let error):
          self.message = "Change failed: \(error.localizedDescription)"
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
        self.refresh()
        switch result {
        case .success:
          self.message = "Custom flag \(domain)/\(name): \(enabled ? "forced on" : "forced off")."
        case .failure(let error):
          self.message = "Add failed: \(error.localizedDescription)"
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
        self.refresh()
        guard self.overridesLoaded else { return }
        switch result {
        case .success(let summary):
          if summary.changedFlags == 0 {
            self.message = "\(title): all flags already matched."
          } else {
            self.message =
              "\(title): \(summary.changedFlags) flag(s) in \(summary.changedDomains) domain(s) updated. Restart affected apps or reboot."
          }
        case .failure(let error):
          self.message = "Preset failed: \(error.localizedDescription) Review the current values before retrying."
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
        self.refresh()
        switch result {
        case .success:
          self.message = "Directory ownership restored."
        case .failure(let error):
          self.message = "Ownership repair failed: \(error.localizedDescription)"
        }
      }
    }
  }
}
