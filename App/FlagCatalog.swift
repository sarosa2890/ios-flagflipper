import CoreFoundation
import Foundation

struct FlagID: Hashable {
  let domain: String
  let name: String
}

enum OverrideState: Equatable {
  case unread
  case inherited
  case on
  case off

  var label: String {
    switch self {
    case .unread: return "Override not read"
    case .inherited: return "Use default"
    case .on: return "Forced on"
    case .off: return "Forced off"
    }
  }
}

struct FlagRecord: Identifiable {
  let key: FlagID
  let defaultEnabled: Bool?
  let developmentPhase: String?
  let override: OverrideState
  let isDefinedBySystem: Bool

  var id: String { "\(key.domain)/\(key.name)" }
  var defaultLabel: String {
    if let defaultEnabled { return defaultEnabled ? "On" : "Off" }
    return "Unspecified"
  }
}

struct FlagPresetEntry: Hashable {
  let domain: String
  let name: String
  let enabled: Bool

  var id: FlagID { FlagID(domain: domain, name: name) }

  func matches(_ overrides: [FlagID: OverrideState]) -> Bool {
    overrides[id] == (enabled ? .on : .off)
  }
}

enum FlagPresetCategory: String, CaseIterable {
  case appearance = "Appearance"
  case solarium = "Solarium Tests"
  case ui = "UI Experiments"
  case legacy = "Legacy UI"
}

enum FlagPresetRisk: String {
  case test = "Test"
  case experimental = "Experimental"
  case caution = "Caution"
}

struct PresetPlan: Equatable {
  let force: [FlagPresetEntry]
  let restore: [FlagPresetEntry]

  var isEmpty: Bool { force.isEmpty && restore.isEmpty }
}

struct FlagPreset: Identifiable {
  let id: String
  let title: String
  let summary: String
  let category: FlagPresetCategory
  let risk: FlagPresetRisk
  let entries: [FlagPresetEntry]
  // Clear only the specified conflicting values. Opposite manual settings stay intact.
  var restoreIfMatched: [FlagPresetEntry] = []

  var targets: [FlagPresetEntry] { entries + restoreIfMatched }

  func plan(for overrides: [FlagID: OverrideState]) -> PresetPlan {
    PresetPlan(
      force: entries.filter { !$0.matches(overrides) },
      restore: restoreIfMatched.filter { $0.matches(overrides) })
  }

  static let swiftUI = FlagPresetEntry(domain: "SwiftUI", name: "Solarium", enabled: false)
  static let companions = [
    FlagPresetEntry(domain: "AppleMediaServices", name: "Solarium", enabled: false),
    FlagPresetEntry(domain: "CoreCDP", name: "SolariumV2", enabled: false),
    FlagPresetEntry(domain: "Mail", name: "SolariumSearch", enabled: false),
  ]
  static let core = [swiftUI] + companions
  static let icons = [
    FlagPresetEntry(domain: "IconServices", name: "EnhancedGlass", enabled: false),
    FlagPresetEntry(domain: "IconServices", name: "SolariumCornerRadius", enabled: false),
  ]
  static let hud = FlagPresetEntry(domain: "SpringBoard", name: "SolariumElasticHUD", enabled: false)
  static let extras = [hud] + icons + [
    FlagPresetEntry(domain: "DocumentCamera", name: "CaptureLiquidGlass", enabled: false),
    FlagPresetEntry(domain: "Photos", name: "SolariumGridMagicPocket", enabled: false),
    FlagPresetEntry(domain: "Sharing", name: "ShareSheetSolarium", enabled: false),
  ]
  static let cornerPocket = FlagPresetEntry(domain: "SpringBoard", name: "CornerPocket", enabled: true)

  static let balanced = FlagPreset(
    id: "ios18-balanced",
    title: "iOS 18 — Balanced",
    summary: "Try the classic notification styling without forcing SwiftUI or icon rendering off. Some modern elements may remain. Keyboard appearance is system controlled.",
    category: .appearance,
    risk: .test,
    entries: companions,
    restoreIfMatched: [swiftUI] + icons)

  static let catalog: [FlagPreset] = [
    balanced,
    FlagPreset(
      id: "swiftui-solarium-only",
      title: "SwiftUI Solarium Only",
      summary: "Change the SwiftUI appearance switch alone. Other overrides stay active.",
      category: .solarium,
      risk: .test,
      entries: [swiftUI]),
    FlagPreset(
      id: "solarium-companions",
      title: "Solarium Companion Trio",
      summary: "Test three overrides that can change notification backgrounds and controls.",
      category: .solarium,
      risk: .test,
      entries: companions),
    FlagPreset(
      id: "solarium-core",
      title: "iOS 18 Style — Core",
      summary: "Four Solarium overrides. Leaves icon settings untouched. Applying Core does not clear Full Off extras.",
      category: .solarium,
      risk: .test,
      entries: core),
    FlagPreset(
      id: "solarium-full",
      title: "Liquid Glass — Full Off",
      summary: "Adds six overrides to Core, including icon rendering and SpringBoard. Watch for blank icons, missing tiles and transparent backgrounds.",
      category: .solarium,
      risk: .caution,
      entries: core + extras),
    FlagPreset(
      id: "ios27-fun-extras",
      title: "iOS 27 Fun Extras",
      summary:
        "Force-on Posters/Duvet, SpringBoard/SwiftUITimeAnimation, and Music/phoenix: wallpaper Done returns to the Lock Screen, animated clock, and Stories-style track previews.",
      category: .ui,
      risk: .experimental,
      entries: [
        FlagPresetEntry(domain: "Posters", name: "Duvet", enabled: true),
        FlagPresetEntry(domain: "SpringBoard", name: "SwiftUITimeAnimation", enabled: true),
        FlagPresetEntry(domain: "Music", name: "phoenix", enabled: true),
      ]),
    FlagPreset(
      id: "classic-photos",
      title: "Classic Photos UI",
      summary:
        "Force-off Photos/Lemonade to test the older Photos interface. It may do nothing or glitch Photos on iOS 27.",
      category: .ui,
      risk: .experimental,
      entries: [
        FlagPresetEntry(domain: "Photos", name: "Lemonade", enabled: false)
      ]),
    FlagPreset(
      id: "corner-pocket",
      title: "Notification Morph (CornerPocket)",
      summary:
        "Force-on SpringBoard/CornerPocket to test the Notification Center morph out of the status-bar clock. It may require the new Siri Spotlight UI and can destabilize SpringBoard.",
      category: .ui,
      risk: .caution,
      entries: [cornerPocket]),
    FlagPreset(
      id: "legacy-extras",
      title: "iOS 18 Legacy Extras",
      summary:
        "Force-enables the legacy UI switches bundled with the community iOS 18 Global.plist (AppKit, Messages, Siri UI, SpringBoard, and more).",
      category: .legacy,
      risk: .experimental,
      entries: [
        FlagPresetEntry(domain: "AppKit", name: "Glade", enabled: true),
        FlagPresetEntry(domain: "InCallService", name: "CleethorpesEnabled", enabled: true),
        FlagPresetEntry(domain: "Kettle", name: "SensitiveUI", enabled: true),
        FlagPresetEntry(domain: "Messages", name: "gp", enabled: true),
        FlagPresetEntry(domain: "Messages", name: "i", enabled: true),
        FlagPresetEntry(domain: "Messages", name: "m", enabled: true),
        FlagPresetEntry(domain: "Messages", name: "p", enabled: true),
        FlagPresetEntry(domain: "SiriUI", name: "Pym", enabled: true),
        FlagPresetEntry(domain: "SpringBoard", name: "Avocado", enabled: true),
        FlagPresetEntry(domain: "SpringBoard", name: "Dewey", enabled: true),
        FlagPresetEntry(domain: "SpringBoard", name: "FluidAutoPiPForHomeButton", enabled: true),
        FlagPresetEntry(domain: "SpringBoard", name: "Huey", enabled: true),
        FlagPresetEntry(domain: "SpringBoard", name: "LoL", enabled: true),
        FlagPresetEntry(domain: "SpringBoard", name: "PictureInPicture", enabled: true),
      ]),
  ]
}

// These groups only remove existing overrides. A match does not prove which
// preset created it or which flag caused a rendering problem.
struct AppearanceReset: Identifiable {
  let title: String
  let summary: String
  let entries: [FlagPresetEntry]
  var id: String { title }

  func matching(_ overrides: [FlagID: OverrideState]) -> AppearanceReset? {
    let active = entries.filter { $0.matches(overrides) }
    guard !active.isEmpty else { return nil }
    return AppearanceReset(title: title, summary: summary, entries: active)
  }

  func selected(excluding excluded: Set<FlagID>) -> [FlagPresetEntry] {
    entries.filter { !excluded.contains($0.id) }
  }

  static let options = [
    AppearanceReset(
      title: "White icons",
      summary: "Restore matching IconServices settings. Leave Core unchanged.",
      entries: FlagPreset.icons),
    AppearanceReset(
      title: "Notification Center",
      summary: "Restore the notification companion settings and CornerPocket animation. Leave SwiftUI unchanged.",
      entries: FlagPreset.companions + [FlagPreset.cornerPocket]),
    AppearanceReset(
      title: "Full Off extras",
      summary: "Remove additional settings from Full Off, including icons and the SpringBoard HUD. Leave Core unchanged.",
      entries: FlagPreset.extras),
    AppearanceReset(
      title: "Transparent keyboard or missing backgrounds",
      summary: "Review Solarium settings. Restoring them may remove the iOS 18 look. There is no keyboard-specific switch here.",
      entries: FlagPreset.core + FlagPreset.extras),
  ]
}

enum FlagCatalog {
  typealias Definitions = [String: [String: [String: Any]]]
  static let systemDirectory = "/System/Library/FeatureFlags/Domain"

  static func validComponent(_ name: String) -> Bool {
    !name.isEmpty && name != "." && name != ".." && name.utf8.count <= 200
      && name.utf8.allSatisfy {
        ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122)
          || ($0 >= 48 && $0 <= 57) || $0 == 45 || $0 == 46 || $0 == 95
      }
  }

  static func validFlagName(_ name: String) -> Bool {
    !name.isEmpty && name.utf8.count <= 512
      && !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
  }

  static func bool(_ value: Any?) -> Bool? {
    guard let number = value as? NSNumber,
      CFGetTypeID(number) == CFBooleanGetTypeID()
    else { return nil }
    return number.boolValue
  }

  static func parseDomain(_ data: Data) throws -> [String: [String: Any]] {
    guard data.count <= 1_048_576,
      let root = try PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: Any]
    else { throw FlagError("Invalid feature flag domain plist") }
    var result: [String: [String: Any]] = [:]
    for (name, value) in root {
      guard validFlagName(name), let fields = value as? [String: Any] else {
        throw FlagError("Invalid flag entry \(name)")
      }
      result[name] = fields
    }
    return result
  }

  static func load() -> (definitions: Definitions, liveCount: Int) {
    var definitions: Definitions = [:]
    var liveCount = 0
    if let names = try? FileManager.default.contentsOfDirectory(atPath: systemDirectory) {
      for file in names where file.hasSuffix(".plist") {
        let domain = String(file.dropLast(6))
        guard validComponent(domain) else { continue }
        let path = "\(systemDirectory)/\(file)"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let entries = try? parseDomain(data)
        else { continue }
        definitions[domain] = entries
        liveCount += 1
      }
    }
    return (definitions, liveCount)
  }
}

struct FlagError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
