import ApplicationServices
import Foundation
import os

/// A snapshot of the settings the event tap reads on every key press.
struct LayerConfig {
  private struct Rule {
    let mapping: KeyRemap
    let pattern: ModifierPattern
  }

  private var rules = [[Rule]](repeating: [], count: 128)
  var layer = LayerKey.capsLock
  var enabled = false
  var reportsActivity = false

  init() {}

  /// A plain mapping that shares its key with a shortcut must run after shortcut matching.
  /// All other plain mappings can stay on the keyboard and work without Accessibility.
  static func eventSources(_ remaps: [KeyRemap]) -> Set<UInt16> {
    Set(remaps.filter(\.needsEventTap).map(\.from))
  }

  init(remaps: [KeyRemap], layer: LayerKey, enabled: Bool, reportsActivity: Bool = false) {
    let sources = Self.eventSources(remaps)
    let sorted = remaps.sorted {
      let lhs = ($0.required.count + ($0.withLayer ? 1 : 0), $0.withLayer ? 1 : 0, -$0.allowed.count)
      let rhs = ($1.required.count + ($1.withLayer ? 1 : 0), $1.withLayer ? 1 : 0, -$1.allowed.count)
      return lhs > rhs
    }
    for remap in sorted where sources.contains(remap.from) && remap.from < 128 && !RemappableKeys.isModifier(remap.to) {
      rules[Int(remap.from)].append(Rule(mapping: remap, pattern: ModifierPattern(remap)))
    }
    self.layer = layer
    self.enabled = enabled
    self.reportsActivity = reportsActivity
  }

  func holdsLayer(_ flags: CGEventFlags) -> Bool {
    flags.contains(layer.flag) && flags.rawValue & layer.deviceBit != 0
  }

  func translate(_ code: UInt16, flags: CGEventFlags) -> (code: UInt16, flags: CGEventFlags)? {
    guard enabled, code < 128 else { return nil }
    for rule in rules[Int(code)] {
      var raw = flags.rawValue
      if rule.mapping.withLayer {
        guard holdsLayer(flags) else { continue }
        raw = ModifierPattern.removing(layer.deviceBit, from: raw)
      }
      if var output = rule.pattern.flags(for: raw, key: code) {
        output &= ~(CGEventFlags.maskSecondaryFn.rawValue | CGEventFlags.maskNumericPad.rawValue)
        return (rule.mapping.to, CGEventFlags(rawValue: output).union(Self.keyFlags(rule.mapping.to)))
      }
    }
    return nil
  }

  /// Flags a real keyboard sets on a key, which some apps check.
  static func keyFlags(_ code: UInt16) -> CGEventFlags {
    switch code {
    case 123...126: [.maskSecondaryFn, .maskNumericPad]
    case 96...122: .maskSecondaryFn  // F keys, Home, End, Page Up and Down, Forward Delete
    default: []
    }
  }
}

/// Rewrites layer key presses in a session event tap that runs on its own thread,
/// so typing never waits on the UI.
final class LayerEngine: @unchecked Sendable {
  /// Marks events this engine posts.
  static let marker: Int64 = 0x4361_7073_4B65_7973

  private let config = OSAllocatedUnfairLock(initialState: LayerConfig())
  private let fired: @Sendable (UInt16) -> Void
  private var tap: CFMachPort?
  // Used only on the tap thread.
  private let source = CGEventSource(stateID: .privateState)
  /// What each physical key sent on its last press, so its repeats and release match even
  /// after the layer key is let go.
  private var held = [(code: UInt16, flags: CGEventFlags)?](repeating: nil, count: 128)

  init(fired: @escaping @Sendable (UInt16) -> Void = { _ in }) {
    self.fired = fired
  }

  var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

  func update(_ new: LayerConfig) {
    config.withLock { $0 = new }
  }

  /// Starts the tap once Accessibility is allowed. Returns whether it's running.
  @discardableResult func start() -> Bool {
    if let tap {
      if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
      return true
    }
    guard AXIsProcessTrusted() else { return false }
    let mask = CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue)
    guard let tap = CGEvent.tapCreate(
      tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
      eventsOfInterest: mask,
      callback: { proxy, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let engine = Unmanaged<LayerEngine>.fromOpaque(context).takeUnretainedValue()
        return engine.handle(type, event, proxy)
      }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return false }
    self.tap = tap
    let runLoopSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
    // The tap reaches the engine through an unretained pointer, so the thread keeps it alive.
    let thread = Thread { [self] in
      CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
      CGEvent.tapEnable(tap: tap, enable: true)
      withExtendedLifetime(self) { CFRunLoopRun() }
    }
    thread.name = "Remapster event tap"
    thread.qualityOfService = .userInteractive
    thread.start()
    return true
  }

  private func handle(_ type: CGEventType, _ event: CGEvent, _ proxy: CGEventTapProxy)
    -> Unmanaged<CGEvent>?
  {
    let pass = Unmanaged.passUnretained(event)
    switch type {
    case .keyDown, .keyUp: break
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      return pass
    default: return pass
    }
    guard event.getIntegerValueField(.eventSourceUserData) != Self.marker else { return pass }
    let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
    guard code < 128 else { return pass }
    let index = Int(code)
    let send: (code: UInt16, flags: CGEventFlags)
    if type == .keyUp {
      guard let previous = held[index] else { return pass }
      held[index] = nil
      send = previous
    } else {
      let repeating = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
      let (translated, reports) = config.withLock { ($0.translate(code, flags: event.flags), $0.reportsActivity) }
      if repeating {
        // Never start translating partway through a held key, but keep translating one that started in the layer.
        guard let previous = held[index] else { return pass }
        // Releasing a modifier mid-repeat must never produce a different key without a key-down.
        if let translated, translated.code == previous.code {
          send = translated
        } else {
          send = previous
        }
      } else {
        guard let translated else {
          held[index] = nil
          return pass
        }
        send = translated
        if reports { fired(code) }
      }
      held[index] = send
    }
    guard let output = CGEvent(keyboardEventSource: source, virtualKey: send.code, keyDown: type == .keyDown)
    else { return pass }
    output.flags = send.flags
    output.timestamp = event.timestamp
    for field in [CGEventField.keyboardEventAutorepeat, .keyboardEventKeyboardType] {
      output.setIntegerValueField(field, value: event.getIntegerValueField(field))
    }
    output.setIntegerValueField(.eventSourceUserData, value: Self.marker)
    output.tapPostEvent(proxy)
    return nil
  }
}
