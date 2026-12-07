import CoreGraphics
import SwiftUI

/// A key that acts as another, on every keyboard. A layer remap only applies while the layer key is held.
struct KeyRemap: Codable, Identifiable, Equatable {
  var id = UUID()
  /// macOS virtual key codes.
  var from: UInt16
  var to: UInt16
  var withLayer = false

  var required: Set<ShortcutModifier>
  var sent: Set<ShortcutModifier>
  var allowed: Set<ModifierFamily>

  var needsEventTap: Bool { withLayer || !required.isEmpty || !sent.isEmpty || allowed.count != ModifierFamily.allCases.count }

  init(id: UUID = UUID(), from: UInt16, to: UInt16, withLayer: Bool = false,
    required: Set<ShortcutModifier> = [], sent: Set<ShortcutModifier> = [],
    allowed: Set<ModifierFamily> = Set(ModifierFamily.allCases)) {
    self.required = required
    self.sent = sent
    self.allowed = allowed
    self.id = id
    self.from = from
    self.to = to
    self.withLayer = withLayer
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(UUID.self, forKey: .id)
    from = try container.decode(UInt16.self, forKey: .from)
    to = try container.decode(UInt16.self, forKey: .to)
    required = try container.decodeIfPresent(Set<ShortcutModifier>.self, forKey: .required) ?? []
    sent = try container.decodeIfPresent(Set<ShortcutModifier>.self, forKey: .sent) ?? []
    allowed = try container.decodeIfPresent(Set<ModifierFamily>.self, forKey: .allowed) ?? Set(ModifierFamily.allCases)
    withLayer = try container.decodeIfPresent(Bool.self, forKey: .withLayer) ?? false
  }

  /// Left Command and Left Option trade places, for PC keyboards where Alt sits beside the space bar.
  static var commandOptionSwap: [Self] { [KeyRemap(from: 55, to: 58), KeyRemap(from: 58, to: 55)] }

  /// With the layer: J up, M down, K left, L right, H Return, ; Delete.
  static var homeRowArrows: [Self] {
    [(38, 126), (46, 125), (40, 123), (37, 124), (4, 36), (41, 51)]
      .map { KeyRemap(from: $0, to: $1, withLayer: true) }
  }

  static var wordShortcuts: [Self] {
    homeRowArrows.filter { [123, 124, 51].contains($0.to) }.map {
      KeyRemap(from: $0.from, to: $0.to, withLayer: true, required: [.leftControl], sent: [.leftOption], allowed: [.shift])
    }
  }

  func sameTrigger(_ other: KeyRemap) -> Bool {
    from == other.from && withLayer == other.withLayer && required == other.required && allowed == other.allowed
  }

  func sameKeys(_ other: KeyRemap) -> Bool {
    sameTrigger(other) && to == other.to && sent == other.sent
  }
}

/// Keys Remapster can remap, by macOS virtual key code, with their HID usage.
enum RemappableKeys {
  static func usage(_ code: UInt16) -> UInt64? { usages[code] }

  /// Keyboard page (7) unless noted.
  private static let usages: [UInt16: UInt64] = {
    let keyboard: [UInt16: UInt64] = [
      0: 0x04, 11: 0x05, 8: 0x06, 2: 0x07, 14: 0x08, 3: 0x09, 5: 0x0A, 4: 0x0B, 34: 0x0C, 38: 0x0D,
      40: 0x0E, 37: 0x0F, 46: 0x10, 45: 0x11, 31: 0x12, 35: 0x13, 12: 0x14, 15: 0x15, 1: 0x16, 17: 0x17,
      32: 0x18, 9: 0x19, 13: 0x1A, 7: 0x1B, 16: 0x1C, 6: 0x1D,
      18: 0x1E, 19: 0x1F, 20: 0x20, 21: 0x21, 23: 0x22, 22: 0x23, 26: 0x24, 28: 0x25, 25: 0x26, 29: 0x27,
      36: 0x28, 53: 0x29, 51: 0x2A, 48: 0x2B, 49: 0x2C, 27: 0x2D, 24: 0x2E, 33: 0x2F, 30: 0x30, 42: 0x31,
      41: 0x33, 39: 0x34, 50: 0x35, 43: 0x36, 47: 0x37, 44: 0x38, 57: 0x39, 10: 0x64,
      122: 0x3A, 120: 0x3B, 99: 0x3C, 118: 0x3D, 96: 0x3E, 97: 0x3F, 98: 0x40, 100: 0x41, 101: 0x42,
      109: 0x43, 103: 0x44, 111: 0x45, 105: 0x68, 107: 0x69, 113: 0x6A, 106: 0x6B, 64: 0x6C, 79: 0x6D,
      80: 0x6E, 90: 0x6F,
      114: 0x49, 115: 0x4A, 116: 0x4B, 117: 0x4C, 119: 0x4D, 121: 0x4E, 124: 0x4F, 123: 0x50, 125: 0x51,
      126: 0x52,
      59: 0xE0, 56: 0xE1, 58: 0xE2, 55: 0xE3, 62: 0xE4, 60: 0xE5, 61: 0xE6, 54: 0xE7,
    ]
    var all = keyboard.mapValues { 0x7_0000_0000 | $0 }
    all[63] = 0xFF_0000_0003  // fn, on Apple's vendor page
    return all
  }()

  /// Keys offered in the "Choose" menu, besides any key you can press.
  static let groups: [(title: String, codes: [UInt16])] = [
    ("Modifiers", [57, 59, 62, 56, 60, 58, 61, 55, 54, 63]),
    ("Editing", [53, 48, 36, 51, 117, 49]),
    ("Navigation", [126, 125, 123, 124, 115, 119, 116, 121]),
    ("Function keys", [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]),
  ]

  /// Modifier keys arrive as flag changes, which the layer can't remap.
  static func isModifier(_ code: UInt16) -> Bool { modifierBits[code] != nil || code == 57 || code == 63 }

  /// Device flag set while a modifier key is down, to tell its press from its release.
  static let modifierBits: [UInt16: UInt64] = [
    59: DeviceFlag.leftControl, 62: DeviceFlag.rightControl, 56: 0x2, 60: 0x4,
    58: DeviceFlag.leftOption, 61: DeviceFlag.rightOption, 55: DeviceFlag.leftCommand, 54: DeviceFlag.rightCommand,
  ]
}

/// The key you hold to turn on the layer.
enum LayerKey: String, CaseIterable, Codable, Identifiable {
  case capsLock, rightCommand, rightOption

  var id: Self { self }

  var name: String {
    switch self {
    case .capsLock: "Caps Lock"
    case .rightCommand: "Right Command"
    case .rightOption: "Right Option"
    }
  }

  var symbol: String {
    switch self {
    case .capsLock: "⇪"
    case .rightCommand: "⌘"
    case .rightOption: "⌥"
    }
  }

  /// Short label for keycaps. Spelled out for Caps Lock, whose ⇪ looks like Shift at small sizes.
  var keycap: String { self == .capsLock ? "Caps Lock" : "Right " + symbol }

  /// macOS key code of the physical key.
  var keyCode: UInt16 {
    switch self {
    case .capsLock: 57
    case .rightCommand: 54
    case .rightOption: 61
    }
  }

  /// Device flag for the physical key. Caps Lock arrives as Right Control (see `KeyboardMapping`).
  var deviceBit: UInt64 {
    switch self {
    case .capsLock: DeviceFlag.rightControl
    case .rightCommand: DeviceFlag.rightCommand
    case .rightOption: DeviceFlag.rightOption
    }
  }

  /// Device flag for the left-hand twin, which keeps the modifier when held with the layer key.
  var leftBit: UInt64 {
    switch self {
    case .capsLock: DeviceFlag.leftControl
    case .rightCommand: DeviceFlag.leftCommand
    case .rightOption: DeviceFlag.leftOption
    }
  }

  var flag: CGEventFlags {
    switch self {
    case .capsLock: .maskControl
    case .rightCommand: .maskCommand
    case .rightOption: .maskAlternate
    }
  }
}

/// Side-specific modifier bits in `CGEventFlags` (NX_DEVICE…KEYMASK in IOLLEvent.h).
enum DeviceFlag {
  static let leftControl: UInt64 = 0x1
  static let leftCommand: UInt64 = 0x8
  static let rightCommand: UInt64 = 0x10
  static let leftOption: UInt64 = 0x20
  static let rightOption: UInt64 = 0x40
  static let rightControl: UInt64 = 0x2000
}

@MainActor final class Settings: ObservableObject {
  private let store: UserDefaults
  /// Called after any setting changes.
  var changed: () -> Void = {}

  @Published var remaps: [KeyRemap] {
    didSet { save(remaps, "remaps.v2"); changed() }
  }
  @Published var layer: LayerKey {
    didSet { store.set(layer.rawValue, forKey: "layer"); changed() }
  }
  @Published var enabled: Bool {
    didSet { store.set(enabled, forKey: "enabled"); changed() }
  }
  @Published var onboarded: Bool {
    didSet { store.set(onboarded, forKey: "onboarded") }
  }

  init(store: UserDefaults = .standard) {
    self.store = store
    layer = store.string(forKey: "layer").flatMap(LayerKey.init(rawValue:)) ?? .capsLock
    if let saved: [KeyRemap] = Self.load("remaps.v2", from: store) {
      remaps = saved
    } else {
      let old = Self.load("remaps.v1", from: store) ?? KeyRemap.homeRowArrows
      let wordsEnabled = store.object(forKey: "controlMovesByWord") as? Bool ?? true
      var migrated = old
      if wordsEnabled {
        // Keep custom layer mappings and deleted keys as the user configured them.
        for base in old where base.withLayer {
          if let preset = KeyRemap.wordShortcuts.first(where: { $0.from == base.from && $0.to == base.to }) {
            migrated.append(preset)
          } else if !KeyRemap.homeRowArrows.contains(where: { $0.sameKeys(base) }) {
            migrated.append(KeyRemap(from: base.from, to: base.to, withLayer: true,
              required: [.leftControl], sent: [.leftOption]))
          }
        }
      }
      remaps = migrated
    }
    enabled = store.object(forKey: "enabled") as? Bool ?? true
    onboarded = store.bool(forKey: "onboarded")
    if store.data(forKey: "remaps.v2") == nil { save(remaps, "remaps.v2") }
  }

  /// Whether any remap waits for the layer key.
  var usesLayer: Bool { remaps.contains(where: \.withLayer) }

  /// Whether Caps Lock holds the layer, so it can't also be remapped by itself.
  var capsLockHoldsLayer: Bool { usesLayer && layer == .capsLock }

  var needsAccessibility: Bool { remaps.contains(where: \.needsEventTap) }

  var hasWordShortcuts: Bool { includes(KeyRemap.wordShortcuts) }

  func setWordShortcuts(_ on: Bool) {
    if on {
      var updated = remaps
      for preset in KeyRemap.wordShortcuts where !updated.contains(where: { $0.sameTrigger(preset) }) {
        updated.append(preset)
      }
      remaps = updated
    } else {
      remaps.removeAll { rule in KeyRemap.wordShortcuts.contains { $0.sameKeys(rule) } }
    }
  }

  var swapsCommandAndOption: Bool { includes(KeyRemap.commandOptionSwap) }
  var hasHomeRowArrows: Bool { includes(KeyRemap.homeRowArrows) }

  private func includes(_ set: [KeyRemap]) -> Bool {
    set.allSatisfy { wanted in remaps.contains { $0.sameKeys(wanted) } }
  }

  func setHomeRowArrows(_ on: Bool) {
    let presets = KeyRemap.homeRowArrows
    var updated = remaps.filter { row in !presets.contains { $0.sameTrigger(row) } }
    if on { updated += presets }
    remaps = updated
  }

  func setSwapsCommandAndOption(_ on: Bool) {
    let keys = Set(KeyRemap.commandOptionSwap.map(\.from))
    var updated = remaps.filter { $0.needsEventTap || !keys.contains($0.from) }
    if on { updated += KeyRemap.commandOptionSwap }
    remaps = updated
  }

  private func save<T: Encodable>(_ value: T, _ key: String) {
    if let data = try? JSONEncoder().encode(value) { store.set(data, forKey: key) }
  }

  private static func load<T: Decodable>(_ key: String, from store: UserDefaults) -> T? {
    store.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
  }
}
