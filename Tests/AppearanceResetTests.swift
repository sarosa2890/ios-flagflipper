// Standalone tests. Only the catalog and in-memory values are needed.
@main
struct AppearanceResetTests {
  static func main() {
    let options = AppearanceReset.options
    let core = FlagPreset.catalog.first { $0.id == "solarium-core" }!.entries
    let full = FlagPreset.catalog.first { $0.id == "solarium-full" }!.entries
    precondition(core.count == 4 && full.count == 10)
    precondition(full.allSatisfy { !$0.enabled })
    precondition(Set(full) == Set(core + FlagPreset.extras))
    precondition(Set(core).isDisjoint(with: FlagPreset.extras))
    precondition(Set(options.map(\.id)).count == options.count)
    precondition(options.count == 4)
    precondition(Set(options[0].entries.map(\.name)) == ["EnhancedGlass", "SolariumCornerRadius"])
    precondition(options[0].entries.allSatisfy { $0.domain == "IconServices" })
    precondition(Set(options[1].entries) == Set(FlagPreset.companions + [FlagPreset.cornerPocket]))
    precondition(options[2].entries == FlagPreset.extras)
    precondition(options[3].entries == full)

    let unrelated = FlagID(domain: "Other", name: "Solarium")
    let universe = full + [FlagPreset.cornerPocket]
    let balanced = FlagPreset.balanced
    precondition(FlagPreset.catalog.first?.id == balanced.id)
    precondition(Set(balanced.targets.map(\.id)).count == 6)
    precondition(balanced.entries == FlagPreset.companions)
    precondition(balanced.restoreIfMatched == [FlagPreset.swiftUI] + FlagPreset.icons)
    let swiftOnly = balanced.plan(for: [FlagPreset.swiftUI.id: .off])
    precondition(swiftOnly.restore == [FlagPreset.swiftUI])
    precondition(swiftOnly.force == FlagPreset.companions)
    let manual = Dictionary(uniqueKeysWithValues: balanced.restoreIfMatched.map { ($0.id, OverrideState.on) })
    precondition(balanced.plan(for: manual).restore.isEmpty)
    precondition(balanced.plan(for: [:]).restore.isEmpty)
    // Cover every combination of active vs. absent overrides in these groups.
    for mask in 0..<(1 << universe.count) {
      var overrides: [FlagID: OverrideState] = [unrelated: .off]
      for (index, entry) in universe.enumerated() where mask & (1 << index) != 0 {
        overrides[entry.id] = entry.enabled ? .on : .off
      }
      let plan = balanced.plan(for: overrides)
      precondition(plan.force == FlagPreset.companions.filter { overrides[$0.id] != .off })
      precondition(plan.restore == ([FlagPreset.swiftUI] + FlagPreset.icons).filter { overrides[$0.id] == .off })
      var result = overrides
      for entry in plan.restore { result[entry.id] = .inherited }
      for entry in plan.force { result[entry.id] = entry.enabled ? .on : .off }
      precondition(balanced.plan(for: result).isEmpty)
      precondition(result[unrelated] == .off)
      for entry in universe where !balanced.targets.contains(entry) {
        precondition(result[entry.id] == overrides[entry.id])
      }
      let revert = AppearanceReset(title: balanced.title, summary: "", entries: balanced.entries)
      precondition(revert.matching(result)?.entries == FlagPreset.companions)
      for option in options {
        let expected = option.entries.filter { overrides[$0.id] != nil }
        let preview = option.matching(overrides)
        precondition((preview == nil) == expected.isEmpty)
        guard let preview else { continue }
        precondition(preview.entries == expected)
        precondition(preview.selected(excluding: []) == expected)
        let excluded = Set(expected.map(\.id))
        precondition(excluded.count == expected.count)
        precondition(preview.selected(excluding: excluded).isEmpty)
        precondition(preview.selected(excluding: [expected[0].id]) == Array(expected.dropFirst()))
      }
    }

    for preset in FlagPreset.catalog {
      let reset = AppearanceReset(title: preset.title, summary: "", entries: preset.entries)
      precondition(reset.matching([:]) == nil)
      for entry in preset.entries {
        let opposite: OverrideState = entry.enabled ? .off : .on
        for state in [opposite, .inherited, .unread] {
          precondition(reset.matching([entry.id: state]) == nil)
        }
        let match = reset.matching([entry.id: entry.enabled ? .on : .off])
        precondition(match?.entries == [entry])
      }
    }
    print("Passed 2048 appearance combinations and \(FlagPreset.catalog.count) preset checks.")
  }
}
