import SwiftUI

struct FlagFlipperView: View {
  @ObservedObject private var access = AccessController.shared
  @StateObject private var store = FlagStore()

  var body: some View {
    TabView {
      NavigationStack {
        FlagsView(store: store)
      }
      .tabItem {
        Label("Flags", systemImage: "flag")
      }

      NavigationStack {
        PresetsView(store: store)
      }
      .tabItem {
        Label("Presets", systemImage: "sparkles")
      }
    }
    .onAppear { store.refresh() }
    .onChange(of: access.isReady) { _, ready in if ready { store.refresh() } }
  }
}

private struct AccessStatusRows: View {
  @ObservedObject private var access = AccessController.shared
  @ObservedObject var store: FlagStore

  var body: some View {
    Text(store.message)
      .font(.subheadline)
      .foregroundStyle(.secondary)
    if !access.isReady {
      Button("Prepare Access") { access.prepare() }
        .disabled(access.isWorking || !DeviceGate.isSupported)
      if access.isWorking { ProgressView(value: access.progress) }
      Text(access.message).font(.caption).foregroundStyle(.secondary)
    }
    if store.needsOwnershipRepair {
      Button("Repair Directory Ownership") { store.repairOwnership() }
        .disabled(!access.isReady)
    }
  }
}

private struct FlagSearchField: View {
  let prompt: String
  @Binding var text: String

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(.secondary)
      TextField(prompt, text: $text)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.search)
      if !text.isEmpty {
        Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
          .labelStyle(.iconOnly)
          .foregroundStyle(.secondary)
          .buttonStyle(.plain)
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 9)
    .background(
      Color(.tertiarySystemFill),
      in: RoundedRectangle(cornerRadius: 12, style: .continuous)
    )
  }
}

private struct FlagsView: View {
  @ObservedObject var store: FlagStore
  @ObservedObject private var access = AccessController.shared
  @State private var search = ""
  @State private var changedOnly = false
  @State private var showingAddFlag = false

  private var visible: [FlagRecord] {
    store.records.filter { record in
      (!changedOnly || record.override == .on || record.override == .off)
        && (search.isEmpty || record.key.domain.localizedCaseInsensitiveContains(search)
          || record.key.name.localizedCaseInsensitiveContains(search))
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      FlagSearchField(prompt: "Search flags or domains", text: $search)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)

      List {
        Section {
          AccessStatusRows(store: store)
          Toggle("Show forced values only", isOn: $changedOnly)
        } header: {
          Text("FlagFlipper")
        } footer: {
          Text("System definitions: \(store.liveDomainCount) live domains. An unspecified default is not an effective-state reading.")
        }

        Section("Flags (\(visible.count))") {
          ForEach(visible) { record in
            flagRow(record)
          }
        }
      }
      .scrollDismissesKeyboard(.immediately)
    }
    .navigationTitle("FlagFlipper")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("Add Flag", systemImage: "plus") { showingAddFlag = true }
          .disabled(!access.isReady || store.isBusy || store.needsOwnershipRepair)
          .accessibilityLabel("Add custom flag")
      }
      ToolbarItem(placement: .primaryAction) {
        Button("Refresh", systemImage: "arrow.clockwise") { store.refresh() }
          .disabled(store.isBusy)
      }
    }
    .sheet(isPresented: $showingAddFlag) {
      AddCustomFlagView(store: store)
    }
  }

  @ViewBuilder
  private func flagRow(_ record: FlagRecord) -> some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        Text(record.key.name).font(.body).textSelection(.enabled)
        Text(record.key.domain)
          .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        Text("\(record.override.label) · Definition: \(record.defaultLabel)")
          .font(.caption2).foregroundStyle(.secondary)
        if let phase = record.developmentPhase {
          Text("Phase: \(phase)").font(.caption2).foregroundStyle(.tertiary)
        }
      }
      Spacer(minLength: 0)
      Menu {
        Button("Force On", systemImage: "checkmark.circle") {
          store.set(record.key, enabled: true)
        }
        Button("Force Off", systemImage: "xmark.circle") {
          store.set(record.key, enabled: false)
        }
        Button("Use Default", systemImage: "arrow.uturn.backward") {
          store.set(record.key, enabled: nil)
        }
      } label: {
        Image(systemName: record.override == .on ? "checkmark.circle.fill"
          : record.override == .off ? "xmark.circle.fill" : "ellipsis.circle")
          .font(.title3)
          .accessibilityLabel("Change \(record.key.domain) / \(record.key.name)")
      }
      .disabled(!access.isReady || store.isBusy || store.needsOwnershipRepair)
    }
    .padding(.vertical, 3)
  }
}

private struct PresetReview: Identifiable {
  let preset: FlagPreset
  let plan: PresetPlan
  var id: String { preset.id }
}

private struct PresetsView: View {
  @ObservedObject var store: FlagStore
  @ObservedObject private var access = AccessController.shared
  @State private var pendingPreset: PresetReview?
  @State private var pendingReset: AppearanceReset?
  @State private var search = ""
  @State private var expandedPresets: Set<String> = []
  @State private var collapsedPresets: Set<String> = []

  private var canChange: Bool {
    access.isReady && store.overridesLoaded && !store.isBusy && !store.needsOwnershipRepair
  }

  private var trimmedSearch: String {
    search.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var matchingPresets: [FlagPreset] {
    let query = trimmedSearch
    return FlagPreset.catalog.filter { matches($0, query: query) }
  }

  private func matchesMetadata(_ preset: FlagPreset, query: String) -> Bool {
    preset.title.localizedCaseInsensitiveContains(query)
      || preset.summary.localizedCaseInsensitiveContains(query)
      || preset.category.rawValue.localizedCaseInsensitiveContains(query)
      || preset.risk.rawValue.localizedCaseInsensitiveContains(query)
  }

  private func matchesEntry(_ entry: FlagPresetEntry, query: String) -> Bool {
    entry.domain.localizedCaseInsensitiveContains(query)
      || entry.name.localizedCaseInsensitiveContains(query)
      || "\(entry.domain)/\(entry.name)".localizedCaseInsensitiveContains(query)
  }

  private func matches(_ preset: FlagPreset, query: String) -> Bool {
    query.isEmpty || matchesMetadata(preset, query: query)
      || preset.targets.contains { matchesEntry($0, query: query) }
  }

  // When a search only matches flags inside a preset, open its flag list so the
  // matching entries are visible without an extra tap.
  private func showsMatchingFlags(_ preset: FlagPreset) -> Bool {
    let query = trimmedSearch
    guard !query.isEmpty, !matchesMetadata(preset, query: query) else { return false }
    return preset.targets.contains { matchesEntry($0, query: query) }
  }

  private func expansion(_ preset: FlagPreset) -> Binding<Bool> {
    Binding(
      get: {
        if expandedPresets.contains(preset.id) { return true }
        if collapsedPresets.contains(preset.id) { return false }
        return showsMatchingFlags(preset)
      },
      set: { isExpanded in
        if isExpanded {
          expandedPresets.insert(preset.id)
          collapsedPresets.remove(preset.id)
        } else {
          expandedPresets.remove(preset.id)
          collapsedPresets.insert(preset.id)
        }
      })
  }

  var body: some View {
    VStack(spacing: 0) {
      FlagSearchField(prompt: "Search presets, flags, or categories", text: $search)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)

      List {
        Section {
          AccessStatusRows(store: store)
        } header: {
          Text("Access")
        } footer: {
          Text("Presets can overlap. Revert lists matching values, including any you set manually.")
        }

        if matches(.balanced, query: trimmedSearch) {
          Section(FlagPresetCategory.appearance.rawValue) {
            presetRow(.balanced)
          }
        }

        if trimmedSearch.isEmpty {
          Section("Restore appearance") {
            if !access.isReady || !store.overridesLoaded {
              Text("Read overrides to check for changes affecting icons, notifications or keyboard backgrounds.")
            } else {
              let active = AppearanceReset.options.compactMap { $0.matching(store.overrides) }
              if active.isEmpty {
                Text("No matching Solarium or notification overrides found.")
              }
              ForEach(active) { option in
                Button {
                  pendingReset = option
                } label: {
                  VStack(alignment: .leading, spacing: 4) {
                    Text(option.title).font(.headline)
                    Text(option.summary).font(.caption).foregroundStyle(.secondary)
                    Text("Review changes (\(option.entries.count))").font(.subheadline)
                  }
                }
                .disabled(!canChange)
              }
            }
          }
        }

        ForEach(FlagPresetCategory.allCases.filter { $0 != .appearance }, id: \.self) { category in
          let presets = matchingPresets.filter { $0.category == category }
          if !presets.isEmpty {
            Section(category.rawValue) {
              ForEach(presets) { preset in
                presetRow(preset)
              }
            }
          }
        }

        if !trimmedSearch.isEmpty && matchingPresets.isEmpty {
          Section {
            Text("No presets or flags match “\(trimmedSearch)”.")
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
        }
      }
      .scrollDismissesKeyboard(.immediately)
    }
    .navigationTitle("Presets")
    .onChange(of: search) { _, _ in
      expandedPresets.removeAll()
      collapsedPresets.removeAll()
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("Refresh", systemImage: "arrow.clockwise") { store.refresh() }
          .disabled(store.isBusy)
      }
    }
    .sheet(item: $pendingPreset) { review in
      applyReview(review)
    }
    .sheet(item: $pendingReset) { reset in
      ResetReview(reset: reset, canChange: canChange) { selected in
        store.restoreDefaults(title: reset.title, entries: selected)
        pendingReset = nil
      }
    }
  }

  private func applyReview(_ review: PresetReview) -> some View {
    NavigationStack {
      List {
        Section {
          Text(review.preset.title).font(.headline)
          Text(review.preset.summary)
        }
        if !review.plan.restore.isEmpty {
          Section("Return to system defaults") {
            ForEach(review.plan.restore, id: \.id) { entry in
              Text("\(entry.domain)/\(entry.name)").font(.body.monospaced())
            }
          }
        }
        if !review.plan.force.isEmpty {
          Section("Set overrides") {
            ForEach(review.plan.force, id: \.id) { entry in
              Text("\(entry.domain)/\(entry.name) → \(entry.enabled ? "On" : "Off")")
                .font(.body.monospaced())
            }
          }
        }
        Section {
          if !review.preset.restoreIfMatched.isEmpty {
            Text("Revert removes matching companion overrides. It will not reapply the settings cleared here.")
          }
          if review.preset.category == .solarium || review.preset.category == .appearance {
            Text("Icons and keyboard backgrounds may still render incorrectly.")
          }
          Text("This can replace manual settings. Keep a backup. A bad flag can prevent the device from starting.")
          Button("Apply Preset", role: .destructive) {
            store.applyPreset(review.preset, reviewed: review.plan)
            pendingPreset = nil
          }
          .disabled(!canChange || review.plan != review.preset.plan(for: store.overrides))
        }
      }
      .navigationTitle("Review changes")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { pendingPreset = nil }
        }
      }
    }
  }

  @ViewBuilder
  private func presetRow(_ preset: FlagPreset) -> some View {
    let plan = preset.plan(for: store.overrides)
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(preset.title).font(.headline)
        Spacer(minLength: 4)
        Text(preset.risk.rawValue)
          .font(.caption2.weight(.semibold))
          .padding(.horizontal, 7)
          .padding(.vertical, 2)
          .background(riskColor(preset.risk).opacity(0.16), in: Capsule())
          .foregroundStyle(riskColor(preset.risk))
      }
      Text(preset.summary).font(.caption).foregroundStyle(.secondary)
      if preset.id == "solarium-core", store.overridesLoaded,
        FlagPreset.extras.contains(where: { $0.matches(store.overrides) }) {
        Text("Full Off extras are active. Review them under Restore appearance before switching to Core.")
          .font(.caption).foregroundStyle(.orange)
      }
      let reset = AppearanceReset(
        title: preset.title, summary: "Remove matching overrides from this preset.", entries: preset.entries
      ).matching(store.overrides)
      HStack(spacing: 10) {
        Button("Apply") {
          pendingPreset = PresetReview(preset: preset, plan: plan)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .disabled(plan.isEmpty)
        Button("Revert") {
          pendingReset = reset
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(reset == nil)
        if store.isBusy { ProgressView().controlSize(.small) }
        Spacer(minLength: 4)
        Text(presetStatus(plan)).font(.caption2).foregroundStyle(.secondary)
      }
      .disabled(!canChange)
      DisclosureGroup("Flags (\(preset.targets.count))", isExpanded: expansion(preset)) {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(preset.targets, id: \.id) { entry in
            let restore = preset.restoreIfMatched.contains(entry)
            let matched = store.overridesLoaded && !plan.force.contains(entry) && !plan.restore.contains(entry)
            let target = restore ? "Clear if forced off" : (entry.enabled ? "Force On" : "Force Off")
            HStack(alignment: .top, spacing: 8) {
              Image(systemName: matched ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(matched ? Color.green : Color.secondary)
                .font(.caption)
                .padding(.top, 2)
              VStack(alignment: .leading, spacing: 2) {
                Text("\(entry.domain)/\(entry.name)")
                  .font(.caption.monospaced())
                  .textSelection(.enabled)
                Text("Target: \(target) · Current: \(entryState(entry))")
                  .font(.caption2)
                  .foregroundStyle(.secondary)
              }
            }
          }
        }
        .padding(.top, 4)
      }
      .font(.caption)
    }
    .padding(.vertical, 4)
  }

  private func presetStatus(_ plan: PresetPlan) -> String {
    guard access.isReady else { return "Prepare access to inspect" }
    guard store.overridesLoaded else { return "Unread" }
    return plan.isEmpty ? "Applied" : "\(plan.force.count + plan.restore.count) pending"
  }

  private func entryState(_ entry: FlagPresetEntry) -> String {
    guard access.isReady, store.overridesLoaded else { return "Unread" }
    return store.overrides[entry.id]?.label ?? "No override"
  }

  private func riskColor(_ risk: FlagPresetRisk) -> Color {
    switch risk {
    case .test: return .blue
    case .experimental: return .orange
    case .caution: return .red
    }
  }
}

private struct ResetReview: View {
  @Environment(\.dismiss) private var dismiss
  @State private var excluded: Set<FlagID> = []
  let reset: AppearanceReset
  let canChange: Bool
  let confirm: ([FlagPresetEntry]) -> Void

  var body: some View {
    let selected = reset.selected(excluding: excluded)
    NavigationStack {
      List {
        Section {
          Text(reset.title).font(.headline)
          Text(reset.summary)
        }
        Section {
          ForEach(reset.entries, id: \.id) { entry in
            let included = !excluded.contains(entry.id)
            Button {
              excluded.formSymmetricDifference([entry.id])
            } label: {
              HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: included ? "checkmark.circle.fill" : "circle")
                  .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                  Text("\(entry.domain)/\(entry.name)").font(.body.monospaced())
                    .foregroundStyle(.primary)
                  Text(included ? (entry.enabled ? "Forced on → Default" : "Forced off → Default") : "Keep current value")
                    .font(.caption).foregroundStyle(.secondary)
                }
              }
            }
            .accessibilityAddTraits(included ? .isSelected : [])
          }
        } header: {
          Text("Select settings to restore (\(selected.count) of \(reset.entries.count))")
        } footer: {
          Text("This also clears matching values set manually or by another preset. Earlier values cannot be recovered. Keep a backup. Appearance may change after a restart.")
        }
        Button("Use System Defaults (\(selected.count))", role: .destructive) {
          confirm(selected)
        }
        .disabled(!canChange || selected.isEmpty)
      }
      .navigationTitle("Review changes")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
  }
}

private struct AddCustomFlagView: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject var store: FlagStore
  @ObservedObject private var access = AccessController.shared
  @State private var domain = ""
  @State private var name = ""
  @State private var enabled = true
  @State private var errorText: String?

  private var trimmedDomain: String {
    domain.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var trimmedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var canAdd: Bool {
    access.isReady && !store.isBusy && !store.needsOwnershipRepair
      && !trimmedDomain.isEmpty && !trimmedName.isEmpty
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Custom Flag") {
          TextField("Domain (for example: Global)", text: $domain)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          TextField("Flag name", text: $name)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          Picker("Initial override", selection: $enabled) {
            Text("Force On").tag(true)
            Text("Force Off").tag(false)
          }
          .pickerStyle(.segmented)
        }

        Section {
          Text("Writes an override entry to FeatureFlags/Domain/\(trimmedDomain.isEmpty ? "<domain>" : trimmedDomain).plist. The flag does not need an existing system definition.")
            .font(.caption)
            .foregroundStyle(.secondary)
          if let errorText {
            Text(errorText)
              .font(.caption)
              .foregroundStyle(.red)
          }
        }
      }
      .scrollDismissesKeyboard(.immediately)
      .interactiveDismissDisabled(store.isBusy)
      .onChange(of: domain) { _, _ in errorText = nil }
      .onChange(of: name) { _, _ in errorText = nil }
      .navigationTitle("Add Custom Flag")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add") {
            guard store.addCustomFlag(
              domain: trimmedDomain, name: trimmedName, enabled: enabled
            ) else {
              errorText = store.message
              return
            }
            dismiss()
          }
          .disabled(!canAdd)
        }
      }
    }
  }
}
