import CoreGraphics
import Foundation
import XCTest

@testable import Remapster

final class LayerConfigTests: XCTestCase {
  /// Caps Lock arrives as Right Control.
  private let caps = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | DeviceFlag.rightControl | 0x100)
  private let leftControl = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | DeviceFlag.leftControl)
  private let shift = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | 0x2)

  private func config(layer: LayerKey = .capsLock, words: Bool = true, enabled: Bool = true) -> LayerConfig {
    LayerConfig(remaps: KeyRemap.homeRowArrows + (words ? KeyRemap.wordShortcuts : []), layer: layer, enabled: enabled)
  }

  func testDefaultKeysTranslateWithCapsLock() throws {
    let expected: [UInt16: UInt16] = [38: 126, 46: 125, 40: 123, 37: 124, 4: 36, 41: 51]
    for (key, output) in expected {
      let result = try XCTUnwrap(config().translate(key, flags: caps))
      XCTAssertEqual(result.code, output)
      XCTAssertFalse(result.flags.contains(.maskControl), "key \(key) kept Control")
      XCTAssertEqual(result.flags.rawValue & DeviceFlag.rightControl, 0)
    }
  }

  func testArrowsCarryFunctionAndKeypadFlags() throws {
    let up = try XCTUnwrap(config().translate(38, flags: caps))
    XCTAssertTrue(up.flags.contains([.maskSecondaryFn, .maskNumericPad]))
    let enter = try XCTUnwrap(config().translate(4, flags: caps))
    XCTAssertFalse(enter.flags.contains(.maskSecondaryFn))
  }

  func testPassesThroughWithoutLayerOrMapping() {
    XCTAssertNil(config().translate(38, flags: []))
    XCTAssertNil(config().translate(38, flags: leftControl), "left Control alone isn't the layer")
    XCTAssertNil(config().translate(0, flags: caps), "A has no mapping")
    XCTAssertNil(config(enabled: false).translate(38, flags: caps))
    XCTAssertNil(config().translate(200, flags: caps))
  }

  func testShiftAndCommandCarryOver() throws {
    let select = try XCTUnwrap(config().translate(40, flags: caps.union(shift)))
    XCTAssertEqual(select.code, 123)
    XCTAssertTrue(select.flags.contains(.maskShift))
    let command = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | DeviceFlag.leftCommand)
    let lineStart = try XCTUnwrap(config().translate(40, flags: caps.union(command)))
    XCTAssertTrue(lineStart.flags.contains(.maskCommand))
  }

  func testLeftControlMovesByWord() throws {
    let word = try XCTUnwrap(config().translate(40, flags: caps.union(leftControl)))
    XCTAssertEqual(word.code, 123)
    XCTAssertTrue(word.flags.contains(.maskAlternate))
    XCTAssertFalse(word.flags.contains(.maskControl))
    let deleteWord = try XCTUnwrap(config().translate(41, flags: caps.union(leftControl).union(shift)))
    XCTAssertEqual(deleteWord.code, 51)
    XCTAssertTrue(deleteWord.flags.contains([.maskAlternate, .maskShift]))
  }

  func testLeftControlStaysWhenWordsAreOff() throws {
    let result = try XCTUnwrap(config(words: false).translate(40, flags: caps.union(leftControl)))
    XCTAssertTrue(result.flags.contains(.maskControl))
    XCTAssertFalse(result.flags.contains(.maskAlternate))
  }

  func testLayerRemapsSendAnyKey() throws {
    let remaps = [KeyRemap(from: 40, to: 115, withLayer: true), KeyRemap(from: 0, to: 53)]
    let config = LayerConfig(remaps: remaps, layer: .capsLock, enabled: true)
    let home = try XCTUnwrap(config.translate(40, flags: caps))
    XCTAssertEqual(home.code, 115)
    XCTAssertTrue(home.flags.contains(.maskSecondaryFn))
    XCTAssertFalse(home.flags.contains(.maskNumericPad))
    XCTAssertNil(config.translate(0, flags: caps), "remaps without the layer are the keyboard's job")
  }

  func testWordPresetMatchesKarabiner() throws {
    let config = config()
    for base in KeyRemap.homeRowArrows {
      for extras: CGEventFlags in [[], shift, [.maskCommand], [.maskAlternate], [.maskAlternate, .maskShift]] {
        let result = try XCTUnwrap(config.translate(base.from, flags: caps.union(leftControl).union(extras)))
        let word = [40, 37, 41].contains(base.from) && extras.isDisjoint(with: [.maskCommand, .maskAlternate])
        XCTAssertEqual(result.code, base.to)
        XCTAssertEqual(result.flags.contains(.maskControl), !word)
        XCTAssertEqual(result.flags.rawValue & DeviceFlag.leftOption != 0, word)
        XCTAssertEqual(result.flags.contains(.maskShift), extras.contains(.maskShift))
        XCTAssertEqual(result.flags.contains(.maskCommand), extras.contains(.maskCommand))
        XCTAssertEqual(result.flags.contains(.maskAlternate), word || extras.contains(.maskAlternate))
      }
    }
  }

  func testGlobalShortcutAndPlainFallbackUseMostSpecificMatchInEitherOrder() throws {
    let chord = KeyRemap(from: 40, to: 40, required: [.leftControl], sent: [.rightCommand], allowed: [.shift])
    let more = KeyRemap(from: 40, to: 125, required: [.leftControl, .leftShift], allowed: [])
    let base = KeyRemap(from: 40, to: 36)
    for rules in [[base, chord, more], [more, chord, base]] {
      let config = LayerConfig(remaps: rules, layer: .capsLock, enabled: true)
      let word = try XCTUnwrap(config.translate(40, flags: leftControl))
      XCTAssertEqual(word.code, 40)
      XCTAssertEqual(word.flags.rawValue, CGEventFlags.maskCommand.rawValue | DeviceFlag.rightCommand)
      XCTAssertEqual(config.translate(40, flags: leftControl.union(shift))?.code, 125)
      XCTAssertEqual(config.translate(40, flags: [])?.code, 36)
      XCTAssertEqual(config.translate(40, flags: caps)?.code, 36)
    }
  }

  func testRightCommandLayer() throws {
    let rightCommand = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | DeviceFlag.rightCommand)
    let config = config(layer: .rightCommand)
    let up = try XCTUnwrap(config.translate(38, flags: rightCommand))
    XCTAssertFalse(up.flags.contains(.maskCommand))
    let both = rightCommand.union(CGEventFlags(rawValue: DeviceFlag.leftCommand))
    XCTAssertTrue(try XCTUnwrap(config.translate(38, flags: both)).flags.contains(.maskCommand),
      "left Command still counts as Command")
    XCTAssertNil(config.translate(38, flags: caps), "Caps Lock isn't the layer key")
  }

  func testRightOptionLayer() throws {
    let rightOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | DeviceFlag.rightOption)
    let left = try XCTUnwrap(config(layer: .rightOption).translate(40, flags: rightOption))
    XCTAssertEqual(left.code, 123)
    XCTAssertFalse(left.flags.contains(.maskAlternate))
  }
}

final class KeyboardMappingTests: XCTestCase {
  private func entry(_ source: UInt64, _ destination: UInt64) -> NSDictionary {
    KeyboardMapping.Entry(source: source, destination: destination).dictionary
  }

  private let commandToOption = KeyboardMapping.Entry(source: 0x7_0000_00E3, destination: 0x7_0000_00E2)
  private let capsToControl = KeyboardMapping.Entry(
    source: KeyboardMapping.capsLock, destination: KeyboardMapping.rightControl)

  func testMergeKeepsTheKeyboardsOwnMappings() {
    let own = entry(0x7_0000_0029, 0x7_0000_0035)
    let result = KeyboardMapping.merged([own], [commandToOption, capsToControl])
    XCTAssertEqual(result, [own, commandToOption.dictionary, capsToControl.dictionary])
  }

  func testOursWinsForTheSameKey() {
    let escape = entry(KeyboardMapping.capsLock, 0x7_0000_0029)
    XCTAssertEqual(KeyboardMapping.merged([escape], [capsToControl]), [capsToControl.dictionary])
    XCTAssertEqual(KeyboardMapping.merged([escape], []), [escape])
  }

  func testWithoutEntriesRemovesOnlyExactMatches() {
    let own = entry(KeyboardMapping.capsLock, 0x7_0000_0029)
    let mapping = [own, commandToOption.dictionary, capsToControl.dictionary]
    XCTAssertEqual(KeyboardMapping.withoutEntries(mapping, [commandToOption, capsToControl]), [own])
  }

  func testEntriesRoundTrip() throws {
    let data = try JSONEncoder().encode([commandToOption, capsToControl])
    XCTAssertEqual(try JSONDecoder().decode([KeyboardMapping.Entry].self, from: data), [commandToOption, capsToControl])
  }
}

final class RemappableKeysTests: XCTestCase {
  func testEveryKeyHasItsOwnUsage() {
    var seen: [UInt64: UInt16] = [:]
    for code in UInt16(0)...200 {
      guard let usage = RemappableKeys.usage(code) else { continue }
      XCTAssertNil(seen[usage], "keys \(seen[usage] ?? 0) and \(code) share a usage")
      seen[usage] = code
    }
    XCTAssertEqual(seen.count, 93)
  }

  func testChoosableKeysCanBeRemapped() {
    for code in RemappableKeys.groups.flatMap(\.codes) {
      XCTAssertNotNil(RemappableKeys.usage(code), "key \(code)")
    }
  }

  func testKnownUsages() {
    XCTAssertEqual(RemappableKeys.usage(57), KeyboardMapping.capsLock)
    XCTAssertEqual(RemappableKeys.usage(62), KeyboardMapping.rightControl)
    XCTAssertEqual(RemappableKeys.usage(0), 0x7_0000_0004, "A")
    XCTAssertEqual(RemappableKeys.usage(55), 0x7_0000_00E3, "left Command")
    XCTAssertEqual(RemappableKeys.usage(58), 0x7_0000_00E2, "left Option")
    XCTAssertEqual(RemappableKeys.usage(63), 0xFF_0000_0003, "fn")
  }
}

final class ModelTests: XCTestCase {
  func testHomeRowArrows() {
    let pairs = Dictionary(uniqueKeysWithValues: KeyRemap.homeRowArrows.map { ($0.from, $0.to) })
    XCTAssertEqual(pairs, [38: 126, 46: 125, 40: 123, 37: 124, 4: 36, 41: 51])
    XCTAssertTrue(KeyRemap.homeRowArrows.allSatisfy(\.withLayer))
  }

  func testRemapsFromEarlierBuildsDecode() throws {
    let id = UUID()
    let data = Data(#"[{"id":"\#(id.uuidString)","from":55,"to":58}]"#.utf8)
    XCTAssertEqual(try JSONDecoder().decode([KeyRemap].self, from: data), [KeyRemap(id: id, from: 55, to: 58)])
  }

  @MainActor func testSettingsPersist() {
    let store = temporaryStore()
    let settings = Settings(store: store)
    XCTAssertEqual(settings.remaps.count, KeyRemap.homeRowArrows.count + 3)
    XCTAssertTrue(settings.hasHomeRowArrows)
    XCTAssertTrue(settings.usesLayer)
    XCTAssertTrue(settings.enabled)
    settings.remaps.removeFirst()
    settings.remaps.append(KeyRemap(from: 53, to: 57))
    settings.layer = .rightOption
    settings.setWordShortcuts(false)
    let reloaded = Settings(store: store)
    XCTAssertEqual(reloaded.remaps, settings.remaps)
    XCTAssertFalse(reloaded.hasHomeRowArrows)
    XCTAssertEqual(reloaded.layer, .rightOption)
    XCTAssertFalse(reloaded.hasWordShortcuts)
  }

  @MainActor func testWordShortcutMigrationPreservesEditsAndOptOut() throws {
    let store = temporaryStore()
    let old = [KeyRemap.homeRowArrows[2], KeyRemap(from: 4, to: 53, withLayer: true)]
    store.set(try JSONEncoder().encode(old), forKey: "remaps.v1")
    let settings = Settings(store: store)
    XCTAssertEqual(Array(settings.remaps.prefix(2)), old)
    XCTAssertEqual(settings.remaps.count, 4)
    XCTAssertEqual(settings.remaps.last?.to, 53)
    settings.remaps.removeLast(2)
    XCTAssertEqual(Settings(store: store).remaps, old, "deleted shortcuts stay deleted after relaunch")
    store.removeObject(forKey: "remaps.v2")
    store.set(false, forKey: "controlMovesByWord")
    XCTAssertEqual(Settings(store: store).remaps, old)
  }

  @MainActor func testGlobalChordAndFallbackUseTapOnlyWhenAvailable() {
    let settings = Settings(store: temporaryStore())
    let chord = KeyRemap(from: 40, to: 123, required: [.leftControl])
    let base = KeyRemap(from: 40, to: 36)
    settings.remaps = [chord, base]
    XCTAssertTrue(settings.needsAccessibility)
    XCTAssertFalse(settings.usesLayer)
    XCTAssertTrue(AppController.entries(for: settings, tapActive: true).isEmpty)
    XCTAssertEqual(AppController.entries(for: settings, tapActive: false), [
      KeyboardMapping.Entry(source: RemappableKeys.usage(40)!, destination: RemappableKeys.usage(36)!)])
  }

  @MainActor func testHomeRowArrowsToggle() {
    let settings = Settings(store: temporaryStore())
    let plainJ = KeyRemap(from: 38, to: 0)
    settings.remaps = [plainJ, KeyRemap(from: 38, to: 125, withLayer: true)]
    XCTAssertFalse(settings.hasHomeRowArrows)
    settings.setHomeRowArrows(true)
    XCTAssertTrue(settings.hasHomeRowArrows)
    XCTAssertEqual(settings.remaps.count, 1 + KeyRemap.homeRowArrows.count, "replaces the earlier layer J")
    settings.setHomeRowArrows(false)
    XCTAssertEqual(settings.remaps, [plainJ])
    XCTAssertFalse(settings.usesLayer)
  }

  @MainActor func testSwapCommandAndOption() {
    let settings = Settings(store: temporaryStore())
    let escape = KeyRemap(from: 53, to: 57)
    settings.remaps = [escape, KeyRemap(from: 55, to: 0)]
    XCTAssertFalse(settings.swapsCommandAndOption)
    settings.setSwapsCommandAndOption(true)
    XCTAssertTrue(settings.swapsCommandAndOption)
    XCTAssertEqual(settings.remaps.map(\.from), [53, 55, 58], "replaces the earlier Command remap")
    settings.setSwapsCommandAndOption(true)
    XCTAssertEqual(settings.remaps.count, 3, "no duplicates")
    settings.setSwapsCommandAndOption(false)
    XCTAssertEqual(settings.remaps, [escape])
  }

  @MainActor func testKeyboardEntries() {
    let settings = Settings(store: temporaryStore())
    settings.remaps = [KeyRemap(from: 55, to: 58), KeyRemap(from: 38, to: 126, withLayer: true), KeyRemap(from: 57, to: 53)]
    let capsToControl = KeyboardMapping.Entry(
      source: KeyboardMapping.capsLock, destination: KeyboardMapping.rightControl)
    let commandToOption = KeyboardMapping.Entry(source: 0x7_0000_00E3, destination: 0x7_0000_00E2)
    let capsToEscape = KeyboardMapping.Entry(source: KeyboardMapping.capsLock, destination: 0x7_0000_0029)

    XCTAssertEqual(AppController.entries(for: settings, tapActive: true), [commandToOption, capsToControl],
      "layer remaps stay out, and the Caps Lock layer wins over a Caps Lock remap")
    XCTAssertEqual(AppController.entries(for: settings, tapActive: false), [commandToOption, capsToEscape],
      "without the layer, Caps Lock is remapped")
    settings.layer = .rightOption
    XCTAssertEqual(AppController.entries(for: settings, tapActive: true), [commandToOption, capsToEscape],
      "another layer key leaves Caps Lock alone")
  }
}

extension XCTestCase {
  /// An empty settings store, cleared again after the test. Tests run one at a time.
  func temporaryStore() -> UserDefaults {
    let name = "app.remapster.tests"
    UserDefaults.standard.removePersistentDomain(forName: name)
    addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
    return UserDefaults(suiteName: name)!
  }
}
