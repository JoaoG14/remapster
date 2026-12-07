import ApplicationServices
import IOKit.hid
import IOKit.hidsystem
import XCTest

@testable import Remapster

/// Posts real key events through the window server and records what the engine sends.
/// A recorder tap after the engine swallows every test event, so nothing reaches other apps.
/// Needs Accessibility for the process running the tests. Run with `REMAPSTER_E2E=1 swift test`.
final class EngineEndToEndTests: XCTestCase {
  private static let testMarker: Int64 = 0x7465_7374
  private final class Recorder {
    var events: [(down: Bool, code: UInt16, flags: CGEventFlags, translated: Bool)] = []
  }

  func testLayerTranslatesRealEvents() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["REMAPSTER_E2E"] == "1", "Set REMAPSTER_E2E=1")
    try XCTSkipUnless(AXIsProcessTrusted(), "Needs Accessibility")

    let engine = LayerEngine()
    XCTAssertTrue(engine.start())
    let global = KeyRemap(from: 79, to: 80, required: [.leftControl], sent: [.rightOption], allowed: [])
    engine.update(LayerConfig(remaps: KeyRemap.homeRowArrows + KeyRemap.wordShortcuts + [global],
      layer: .capsLock, enabled: true))
    defer { engine.update(LayerConfig()) }  // The tap outlives the test; leave it passing keys through.

    let recorder = Recorder()
    let context = Unmanaged.passRetained(recorder)
    defer { context.release() }
    let mask = CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue)
    let tap = try XCTUnwrap(CGEvent.tapCreate(
      tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap, eventsOfInterest: mask,
      callback: { _, type, event, context in
        let marker = event.getIntegerValueField(.eventSourceUserData)
        guard marker == LayerEngine.marker || marker == EngineEndToEndTests.testMarker, let context else {
          return Unmanaged.passUnretained(event)
        }
        let recorder = Unmanaged<Recorder>.fromOpaque(context).takeUnretainedValue()
        recorder.events.append((type == .keyDown,
          UInt16(event.getIntegerValueField(.keyboardEventKeycode)), event.flags, marker == LayerEngine.marker))
        return nil
      }, userInfo: context.toOpaque()))
    let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    defer {
      CGEvent.tapEnable(tap: tap, enable: false)
      CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
    }

    let caps = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | DeviceFlag.rightControl | 0x100)
    let leftControl = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | DeviceFlag.leftControl)
    let shift = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x2)
    func post(_ code: UInt16, down: Bool, _ flags: CGEventFlags, repeating: Bool = false) {
      let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: code, keyDown: down)!
      event.flags = flags
      event.setIntegerValueField(.eventSourceUserData, value: Self.testMarker)
      if repeating { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
      event.post(tap: .cghidEventTap)
    }

    post(38, down: true, caps)  // ⇪ J → ↑
    post(38, down: false, caps)
    post(40, down: true, caps.union(shift))  // ⇪ ⇧ K → ⇧ ←
    post(40, down: false, caps.union(shift))
    post(37, down: true, caps.union(leftControl))  // ⇪ ⌃ L → ⌥ →
    post(37, down: false, caps.union(leftControl))
    post(41, down: true, caps)  // ⇪ ; → ⌫
    post(41, down: false, caps)
    post(0, down: true, caps)  // ⇪ A passes through as Control-A
    post(0, down: false, caps)
    post(46, down: true, caps)  // ⇪ M → ↓, then Caps Lock is let go mid-repeat
    post(46, down: true, [], repeating: true)
    post(46, down: false, [])
    post(4, down: true, [])  // H without the layer stays H
    post(4, down: false, [])

    let command = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | DeviceFlag.leftCommand)
    post(40, down: true, caps.union(leftControl).union(command))
    post(40, down: false, [])
    post(79, down: true, leftControl)
    post(79, down: false, [])

    let deadline = Date().addingTimeInterval(3)
    while recorder.events.count < 19 && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    let events = recorder.events
    XCTAssertEqual(events.map(\.code), [126, 126, 123, 123, 124, 124, 51, 51, 0, 0, 125, 125, 125, 4, 4, 123, 123, 80, 80])
    XCTAssertEqual(events.map(\.down), [true, false, true, false, true, false, true, false, true, false, true, true, false, true, false, true, false, true, false])
    XCTAssertEqual(events.map(\.translated), [true, true, true, true, true, true, true, true, false, false, true, true, true, false, false, true, true, true, true])
    guard events.count == 19 else { return }
    XCTAssertFalse(events[0].flags.contains(.maskControl), "↑ must not carry Control")
    XCTAssertTrue(events[0].flags.contains(.maskSecondaryFn))
    XCTAssertTrue(events[2].flags.contains(.maskShift), "Shift selects")
    XCTAssertTrue(events[4].flags.contains(.maskAlternate), "Control moves by word")
    XCTAssertFalse(events[4].flags.contains(.maskControl))
    XCTAssertTrue(events[8].flags.contains(.maskControl), "unmapped keys keep Control")
    XCTAssertTrue(events[15].flags.contains([.maskCommand, .maskControl]))
    XCTAssertFalse(events[15].flags.contains(.maskAlternate))
    XCTAssertEqual(events[17].flags.rawValue & DeviceFlag.rightOption, DeviceFlag.rightOption)
    XCTAssertEqual(events[17].flags, events[18].flags)
  }
}

/// Applies and removes remaps on the real keyboards. Run with `REMAPSTER_E2E=1 swift test`.
final class KeyboardMappingEndToEndTests: XCTestCase {
  @MainActor func testAppliesAndRestoresOnEveryKeyboard() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["REMAPSTER_E2E"] == "1", "Set REMAPSTER_E2E=1")
    let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    func keyboards() -> [IOHIDServiceClient] {
      (IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []).filter {
        IOHIDServiceClientConformsTo($0, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0
      }
    }
    func mappings() -> [[NSDictionary]] {
      keyboards().map { IOHIDServiceClientCopyProperty($0, "UserKeyMapping" as CFString) as? [NSDictionary] ?? [] }
    }
    let entries = [
      KeyboardMapping.Entry(source: 0x7_0000_00E3, destination: 0x7_0000_00E2),
      KeyboardMapping.Entry(source: 0x7_0000_00E2, destination: 0x7_0000_00E3),
      KeyboardMapping.Entry(source: KeyboardMapping.capsLock, destination: KeyboardMapping.rightControl),
    ]
    func ours(_ mapping: [NSDictionary]) -> Int {
      mapping.filter { item in entries.contains { $0.matches(item) } }.count
    }
    let before = mappings()
    XCTAssertFalse(before.isEmpty, "no keyboards found")
    let store = temporaryStore()
    let mapping = KeyboardMapping(store: store)
    mapping.apply(entries)
    XCTAssertEqual(mappings().map(ours), before.map { _ in entries.count })
    mapping.sync()  // Applying twice must not duplicate entries.
    XCTAssertEqual(mappings().map(ours), before.map { _ in entries.count })
    mapping.apply(Array(entries.prefix(2)))
    XCTAssertEqual(mappings().map(ours), before.map { _ in 2 }, "dropping an entry removes it")
    mapping.apply([])
    XCTAssertEqual(mappings(), before)
    XCTAssertNil(store.data(forKey: "appliedKeyMapping"))
  }
}
