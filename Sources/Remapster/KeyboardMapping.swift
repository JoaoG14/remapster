import AppKit
import IOKit
import IOKit.hidsystem

/// Applies key remaps to every keyboard with the per-keyboard `UserKeyMapping` setting that
/// System Settings' Modifier Keys uses. No driver or permission is needed, and remaps apply
/// before any app sees the key. Turning them off restores each keyboard's previous mapping.
/// macOS drops the setting at restart, and `AppController` clears it when the app quits.
@MainActor final class KeyboardMapping {
  struct Entry: Codable, Equatable {
    /// HID usages, page in the upper 32 bits.
    var source: UInt64
    var destination: UInt64

    var dictionary: NSDictionary {
      [KeyboardMapping.sourceKey: NSNumber(value: source), KeyboardMapping.destinationKey: NSNumber(value: destination)]
    }

    func matches(_ entry: NSDictionary) -> Bool {
      KeyboardMapping.source(of: entry) == source
        && (entry[KeyboardMapping.destinationKey] as? NSNumber)?.uint64Value == destination
    }
  }

  nonisolated static let sourceKey = "HIDKeyboardModifierMappingSrc"
  nonisolated static let destinationKey = "HIDKeyboardModifierMappingDst"
  nonisolated static let capsLock: UInt64 = 0x7_0000_0039
  nonisolated static let rightControl: UInt64 = 0x7_0000_00E4
  private static let appliedKey = "appliedKeyMapping"

  private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
  private let store: UserDefaults
  /// Each keyboard's mapping before Remapster changed it, by registry ID.
  private var originals: [UInt64: [NSDictionary]] = [:]
  /// Entries a previous run left behind, for example after a crash. Never kept as a keyboard's own.
  private let leftovers: [Entry]
  private(set) var entries: [Entry] = []
  private var port: IONotificationPortRef?
  private var iterator: io_iterator_t = 0
  private var pending: Task<Void, Never>?

  init(store: UserDefaults = .standard) {
    self.store = store
    leftovers = store.data(forKey: Self.appliedKey).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
  }

  /// Sets the remaps on every keyboard. Empty restores each keyboard's own mapping.
  func apply(_ new: [Entry]) {
    guard new != entries else { return }
    // Once Caps Lock is remapped it can't be turned off, so turn it off first.
    let remapsCapsLock = { (list: [Entry]) in list.contains { $0.source == Self.capsLock } }
    if remapsCapsLock(new) && !remapsCapsLock(entries) { Self.turnOffCapsLock() }
    entries = new
    if new.isEmpty {
      store.removeObject(forKey: Self.appliedKey)
    } else if let data = try? JSONEncoder().encode(new) {
      store.set(data, forKey: Self.appliedKey)
    }
    sync()
  }

  /// Applies the entries to every keyboard again, including ones connected since.
  func sync() {
    for keyboard in keyboards {
      let id = (IOHIDServiceClientGetRegistryID(keyboard) as? NSNumber)?.uint64Value ?? 0
      let current = IOHIDServiceClientCopyProperty(keyboard, "UserKeyMapping" as CFString) as? [NSDictionary] ?? []
      let desired: [NSDictionary]
      if entries.isEmpty {
        guard let original = originals[id] else { continue }
        desired = original
      } else {
        let original = originals[id] ?? Self.withoutEntries(current, leftovers + entries)
        originals[id] = original
        desired = Self.merged(original, entries)
      }
      if current != desired {
        IOHIDServiceClientSetProperty(keyboard, "UserKeyMapping" as CFString, desired as CFArray)
      }
    }
    if entries.isEmpty { originals.removeAll() }
  }

  /// A keyboard's own mapping with ours on top. Ours wins for any key both remap.
  nonisolated static func merged(_ original: [NSDictionary], _ entries: [Entry]) -> [NSDictionary] {
    let sources = Set(entries.map(\.source))
    return original.filter { source(of: $0).map { !sources.contains($0) } ?? true } + entries.map(\.dictionary)
  }

  nonisolated static func withoutEntries(_ mapping: [NSDictionary], _ entries: [Entry]) -> [NSDictionary] {
    mapping.filter { item in !entries.contains { $0.matches(item) } }
  }

  nonisolated static func source(of entry: NSDictionary) -> UInt64? {
    (entry[sourceKey] as? NSNumber)?.uint64Value
  }

  /// Whether Karabiner-Elements' virtual keyboard is active, which may remap the same keys first.
  var karabinerRunning: Bool {
    keyboards.contains {
      (IOHIDServiceClientCopyProperty($0, "Product" as CFString) as? String)?.contains("Karabiner") == true
    }
  }

  private var keyboards: [IOHIDServiceClient] {
    let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
    return services.filter {
      IOHIDServiceClientConformsTo($0, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0
    }
  }

  /// Re-applies the entries when a keyboard connects.
  func watchKeyboards() {
    guard port == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
    self.port = port
    IONotificationPortSetDispatchQueue(port, .main)
    let callback: IOServiceMatchingCallback = { context, iterator in
      KeyboardMapping.drain(iterator)
      guard let context else { return }
      let mapping = Unmanaged<KeyboardMapping>.fromOpaque(context).takeUnretainedValue()
      MainActor.assumeIsolated { mapping.keyboardConnected() }
    }
    IOServiceAddMatchingNotification(
      port, kIOFirstMatchNotification, IOServiceMatching("IOHIDDevice"), callback,
      Unmanaged.passUnretained(self).toOpaque(), &iterator)
    KeyboardMapping.drain(iterator)
  }

  private func keyboardConnected() {
    guard !entries.isEmpty else { return }
    pending?.cancel()
    // The keyboard's HID service appears shortly after its device.
    pending = Task {
      try? await Task.sleep(for: .seconds(1))
      if !Task.isCancelled { sync() }
    }
  }

  private nonisolated static func drain(_ iterator: io_iterator_t) {
    var object = IOIteratorNext(iterator)
    while object != 0 {
      IOObjectRelease(object)
      object = IOIteratorNext(iterator)
    }
  }

  private static func turnOffCapsLock() {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
    guard service != 0 else { return }
    defer { IOObjectRelease(service) }
    var connection: io_connect_t = 0
    guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS
    else { return }
    defer { IOServiceClose(connection) }
    var on = false
    if IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &on) == KERN_SUCCESS, on {
      IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), false)
    }
  }
}
