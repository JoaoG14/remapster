import CoreGraphics

/// The side matters when Caps Lock (Right Control) and Left Control are held together.
enum ShortcutModifier: UInt16, CaseIterable, Codable, Comparable {
  case leftControl = 59, rightControl = 62, leftOption = 58, rightOption = 61
  case leftShift = 56, rightShift = 60, leftCommand = 55, rightCommand = 54

  static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

  var family: ModifierFamily {
    switch self {
    case .leftControl, .rightControl: .control
    case .leftOption, .rightOption: .option
    case .leftShift, .rightShift: .shift
    case .leftCommand, .rightCommand: .command
    }
  }

  var bit: UInt64 { RemappableKeys.modifierBits[rawValue]! }

  static func held(in flags: CGEventFlags) -> Set<Self> {
    Set(allCases.filter { flags.rawValue & $0.bit != 0 })
  }
}

enum ModifierFamily: String, CaseIterable, Codable {
  case control = "Control", option = "Option", shift = "Shift", command = "Command"

  var flag: CGEventFlags {
    switch self {
    case .control: .maskControl
    case .option: .maskAlternate
    case .shift: .maskShift
    case .command: .maskCommand
    }
  }

  var sideBits: UInt64 {
    switch self {
    case .control: DeviceFlag.leftControl | DeviceFlag.rightControl
    case .option: DeviceFlag.leftOption | DeviceFlag.rightOption
    case .shift: 0x2 | 0x4
    case .command: DeviceFlag.leftCommand | DeviceFlag.rightCommand
    }
  }
}

/// Precomputed masks keep matching and rewriting a key press allocation-free.
struct ModifierPattern {
  let required: UInt64
  let allowed: UInt64
  let output: UInt64
  let acceptsAny: Bool

  init(_ remap: KeyRemap) {
    required = remap.required.reduce(0) { $0 | $1.bit }
    allowed = remap.allowed.reduce(0) { $0 | $1.sideBits | $1.flag.rawValue }
    acceptsAny = remap.allowed.count == ModifierFamily.allCases.count
    output = remap.sent.reduce(0) { $0 | $1.bit | $1.family.flag.rawValue }
  }

  static func removing(_ bits: UInt64, from raw: UInt64) -> UInt64 {
    var result = raw & ~bits
    for family in ModifierFamily.allCases where bits & family.sideBits != 0 && result & family.sideBits == 0 {
      result &= ~family.flag.rawValue
    }
    return result
  }

  func flags(for raw: UInt64, key: UInt16) -> UInt64? {
    guard raw & required == required else { return nil }
    let extra = Self.removing(required, from: raw)
    if !acceptsAny {
      for family in ModifierFamily.allCases where extra & (family.sideBits | family.flag.rawValue) & ~allowed != 0 {
        return nil
      }
      if extra & CGEventFlags.maskAlphaShift.rawValue != 0 { return nil }
      if extra & CGEventFlags.maskSecondaryFn.rawValue != 0 && !LayerConfig.keyFlags(key).contains(.maskSecondaryFn) {
        return nil
      }
    }
    return extra | output
  }
}
