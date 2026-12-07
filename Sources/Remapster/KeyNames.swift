import Carbon.HIToolbox

/// Names for physical keys, using what the current keyboard layout types on them.
@MainActor enum KeyNames {
  private static var cache: (layout: String, names: [UInt16: String])?

  static func name(_ code: UInt16) -> String {
    if let special = special[code] { return special }
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else {
      return fallback(code)
    }
    let layout = property(source, kTISPropertyInputSourceID).map { $0 as! String } ?? ""
    if cache?.layout != layout { cache = (layout, [:]) }
    if let name = cache?.names[code] { return name }
    let name = typed(code, layout: source) ?? fallback(code)
    cache?.names[code] = name
    return name
  }

  /// A short label that fits a small key: symbols for the editing keys.
  static func symbol(_ code: UInt16) -> String {
    [36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 117: "⌦", 49: "␣"][code] ?? name(code)
  }

  private static func typed(_ code: UInt16, layout source: TISInputSource) -> String? {
    guard let data = property(source, kTISPropertyUnicodeKeyLayoutData).map({ $0 as! CFData }) else {
      return nil
    }
    var deadKeys: UInt32 = 0
    var length = 0
    var characters = [UniChar](repeating: 0, count: 4)
    let status = (data as Data).withUnsafeBytes { bytes -> OSStatus in
      guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
      return UCKeyTranslate(
        layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
        OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters)
    }
    guard status == noErr, length > 0 else { return nil }
    let text = String(utf16CodeUnits: characters, count: length).uppercased()
    return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty ? nil : text
  }

  private static func property(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
    TISGetInputSourceProperty(source, key).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
  }

  private static func fallback(_ code: UInt16) -> String { "Key \(code)" }

  private static let special: [UInt16: String] = [
    36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Escape", 71: "Clear", 76: "Enter",
    115: "Home", 116: "Page Up", 117: "⌦", 119: "End", 121: "Page Down",
    123: "←", 124: "→", 125: "↓", 126: "↑",
    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
    101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
    106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20", 114: "Insert",
    54: "Right Command", 55: "Left Command", 56: "Left Shift", 57: "Caps Lock", 58: "Left Option",
    59: "Left Control", 60: "Right Shift", 61: "Right Option", 62: "Right Control", 63: "fn",
  ]
}
