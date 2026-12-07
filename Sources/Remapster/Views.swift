import ServiceManagement
import SwiftUI

/// A remap being added or edited.
struct RemapDraft: Equatable, Identifiable {
  var id = UUID()
  var from: UInt16?
  var to: UInt16?
  var withLayer = false
  var required: Set<ShortcutModifier> = []
  var sent: Set<ShortcutModifier> = []
  var allowed = Set(ModifierFamily.allCases)
  var plain: Bool { !withLayer && required.isEmpty && sent.isEmpty && allowed.count == ModifierFamily.allCases.count }
  /// For a new remap: also send the first key from the second.
  var swap = false
}

struct RootView: View {
  /// The window opens at this size.
  static let windowSize = CGSize(width: 680, height: 660)
  static let minimumSize = CGSize(width: 600, height: 580)
  /// Keeps pages readable in a widened or full-screen window.
  static let maxContentWidth: CGFloat = 820
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var remapDraft: RemapDraft?
  @State private var feedback: ToastMessage?
  @AppStorage("onboardingStep") private var step = 0
  private var pageAnimation: Animation? { reduceMotion ? nil : .smooth(duration: 0.24) }
  private var editing: Bool { remapDraft != nil }

  private var pageTitle: String {
    if app.showingSettings { return "Settings" }
    if let remapDraft {
      return settings.remaps.contains { $0.id == remapDraft.id } ? "Edit remap" : "New remap"
    }
    return "Keys"
  }

  var body: some View {
    ZStack {
      if settings.onboarded {
        mainContent.transition(.opacity)
      } else {
        Onboarding(step: $step).transition(.opacity)
      }
    }
    .frame(minWidth: Self.minimumSize.width, maxWidth: .infinity,
      minHeight: Self.minimumSize.height, maxHeight: .infinity)
    .background(Color(nsColor: .textBackgroundColor))
    .animation(reduceMotion ? .easeOut(duration: 0.14) : .smooth(duration: 0.24), value: settings.onboarded)
  }

  private var mainContent: some View {
    VStack(spacing: 0) {
      HStack {
        Spacer()
        if app.showingSettings || editing {
          Button(action: close) {
            Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
              .frame(width: 30, height: 30).background(.gray.opacity(0.10), in: Circle())
          }
          .buttonStyle(.plain).buttonPointer().keyboardShortcut(.cancelAction)
          .accessibilityLabel(app.showingSettings ? "Close Settings" : "Close editor")
        } else {
          Button { app.showingSettings = true } label: {
            Label("Settings", systemImage: "gearshape")
              .font(.system(size: 12, weight: .semibold))
              .padding(.horizontal, 11).frame(height: 30)
              .background(.gray.opacity(0.10), in: Capsule())
          }.buttonStyle(.plain).buttonPointer()
        }
      }
      .padding(.trailing, 24).frame(height: 59)
      .toast($feedback, alignment: .center)
      .onChange(of: editing || app.showingSettings) { _, _ in
        if feedback?.isError == true { feedback = nil }
      }
      VStack(spacing: 0) {
        pageHeader
        ZStack {
          if let current = remapDraft, !app.showingSettings {
            let saved = settings.remaps.contains { $0.id == current.id }
            RemapEditor(draft: Self.binding($remapDraft, current), isNew: !saved,
              remove: saved ? { removeRemap(current.id) } : nil)
              .padding(.top, 12)
              .transition(.opacity.combined(with: .offset(x: 22)))
          } else if app.showingSettings {
            SettingsPage(feedback: $feedback)
              .transition(.opacity.combined(with: .offset(x: 14)))
          } else {
            KeysPage(
              openRemap: { remapDraft = RemapDraft(id: $0.id, from: $0.from, to: $0.to, withLayer: $0.withLayer,
                required: $0.required, sent: $0.sent, allowed: $0.allowed) },
              addRemap: addRemap)
            .transition(.opacity.combined(with: .offset(x: -14)))
          }
        }
        .animation(pageAnimation, value: editing)
        .animation(pageAnimation, value: app.showingSettings)
      }
      .padding(.horizontal, 60)
      .frame(maxWidth: Self.maxContentWidth)
      .padding(.top, 8)
    }
  }

  private var pageHeader: some View {
    HStack {
      Text(pageTitle).font(.rounded(34, .heavy)).lineLimit(1)
        .foregroundStyle(scheme == .dark ? Color.white : .primary)
        .accessibilityAddTraits(.isHeader).transition(.blurReplace).id(pageTitle)
        .animation(reduceMotion ? nil : .smooth(duration: 0.30), value: pageTitle)
      Spacer()
      if !app.showingSettings {
        Button { editing ? save() : addRemap() } label: {
          ZStack {
            if editing {
              Text("Save").transition(.blurReplace)
            } else {
              Label("Add", systemImage: "plus").transition(.blurReplace)
            }
          }
        }
        .primaryButton(compact: true)
        .disabled(app.recording).opacity(app.recording ? 0.45 : 1)
        .animation(pageAnimation, value: editing)
      }
    }
    .frame(height: 57)
    .animation(pageAnimation, value: app.showingSettings)
  }

  /// A draft's binding that keeps its last value once the draft closes, while its editor animates out.
  /// SwiftUI's `Binding($optional)` would crash reading it then.
  private static func binding<Draft: Identifiable>(_ optional: Binding<Draft?>, _ last: Draft) -> Binding<Draft> {
    Binding(
      get: { optional.wrappedValue ?? last },
      set: { if optional.wrappedValue?.id == $0.id { optional.wrappedValue = $0 } })
  }

  private func addRemap() { remapDraft = RemapDraft() }

  private func close() {
    if app.showingSettings { app.showingSettings = false }
    remapDraft = nil
  }

  private func save() {
    if let remapDraft { saveRemap(remapDraft) }
  }

  private func fail(_ text: String) { feedback = ToastMessage(text: text, isError: true) }

  private func saveRemap(_ draft: RemapDraft) {
    guard let from = draft.from, let to = draft.to else { return fail("Choose both keys.") }
    guard from != to || draft.required != draft.sent else { return fail("Choose a different key to send.") }
    if draft.plain && (RemappableKeys.usage(from) == nil || RemappableKeys.usage(to) == nil) {
      return fail("This key can only be used in a shortcut.")
    }
    let layer = settings.layer
    if draft.withLayer {
      guard from != layer.keyCode else { return fail("\(layer.name) holds the layer. Choose another key.") }
      if draft.required.contains(where: { $0.bit == layer.deviceBit }) {
        return fail("The layer key is already held.")
      }
    }
    if !draft.plain {
      guard !RemappableKeys.isModifier(from), !RemappableKeys.isModifier(to) else {
        return fail("Choose a regular key for each shortcut. Add modifiers alongside it.")
      }
    }
    var additions = [KeyRemap(id: draft.id, from: from, to: to, withLayer: draft.withLayer,
      required: draft.required, sent: draft.sent, allowed: draft.allowed)]
    if draft.swap && draft.plain { additions.append(KeyRemap(from: to, to: from)) }
    let usesLayer = draft.withLayer || settings.remaps.contains { $0.withLayer && $0.id != draft.id }
    if usesLayer, layer == .capsLock,
      additions.contains(where: { !$0.withLayer && $0.from == LayerKey.capsLock.keyCode }) {
      return fail("Caps Lock holds the layer. Choose another layer key in Settings first.")
    }
    for remap in additions {
      if settings.remaps.contains(where: { other in
        other.id != draft.id && other.from == remap.from &&
          ((other.needsEventTap && RemappableKeys.isModifier(remap.to)) ||
           (remap.needsEventTap && RemappableKeys.isModifier(other.to)))
      }) {
        return fail("This key can act as a modifier or trigger shortcuts. Choose another key.")
      }
      if let other = settings.remaps.first(where: {
        $0.sameTrigger(remap) && $0.id != draft.id
      }) {
        let held = remap.withLayer ? "\(layer.name) + " : ""
        return fail("\(held)\(shortcutLabel(other.from, other.required)) already sends \(shortcutLabel(other.to, other.sent)).")
      }
    }
    if let index = settings.remaps.firstIndex(where: { $0.id == draft.id }) {
      settings.remaps[index] = additions[0]
      feedback = ToastMessage(text: "Changes saved")
    } else {
      settings.remaps += additions
      feedback = ToastMessage(text: additions.count > 1 ? "Keys swapped" : "Remap added")
    }
    remapDraft = nil
  }

  private func removeRemap(_ id: UUID) {
    settings.remaps.removeAll { $0.id == id }
    remapDraft = nil
    feedback = ToastMessage(text: "Remap removed")
  }

}

/// Every remap, in one list.
private struct KeysPage: View {
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  let openRemap: (KeyRemap) -> Void
  let addRemap: () -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        StatusNotice().padding(.bottom, 8)
        ForEach(Array(settings.remaps.enumerated()), id: \.element.id) { index, remap in
          if index > 0 { Divider() }
          row(remap)
        }
        if settings.remaps.isEmpty {
          Button(action: addRemap) {
            Label("Remap a key", systemImage: "plus")
              .font(.rounded(14, .semibold)).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity).frame(height: 52)
              .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(.tertiary))
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain).buttonPointer().padding(.top, 6)
        }
      }
      .padding(.bottom, 30)
    }
    .scrollIndicators(.never)
  }

  private func row(_ remap: KeyRemap) -> some View {
    let blocked = !remap.withLayer && settings.capsLockHoldsLayer && remap.from == LayerKey.capsLock.keyCode
    let held = remap.withLayer ? [settings.layer.keycap] : []
    return Button { openRemap(remap) } label: {
      HStack(spacing: 13) {
        SymbolIcon(symbol: "arrow.left.arrow.right", color: .indigo)
        ShortcutCaps(prefix: held, code: remap.from, modifiers: remap.required)
        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
        ShortcutCaps(code: remap.to, modifiers: remap.sent)
        Spacer()
        if blocked {
          Text("Off while Caps Lock holds the layer").font(.caption).foregroundStyle(.orange)
        }
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary).frame(width: 13)
      }
      .opacity(blocked ? 0.6 : 1)
      .padding(.trailing, 20).frame(height: 60).contentShape(Rectangle())
    }
    .buttonStyle(.plain).buttonPointer()
    .accessibilityLabel((held + [shortcutLabel(remap.from, remap.required)]).joined(separator: " ") + " sends \(shortcutLabel(remap.to, remap.sent))")
    .contextMenu {
      Button("Remove", role: .destructive) { settings.remaps.removeAll { $0.id == remap.id } }
    }
  }
}

/// Explains why something isn't working, with the fix.
private struct StatusNotice: View {
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController

  var body: some View {
    if !settings.enabled {
      notice("Remapster is paused.", button: "Resume") { settings.enabled = true }
    } else if settings.needsAccessibility && !app.accessibilityAllowed {
      notice("Allow Accessibility for keyboard shortcuts.", button: "Allow access") {
        app.allowAccess()
        app.openAccessibilitySettings()
      }
    }
  }

  private func notice(_ text: String, button: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 12) {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
      Text(text).font(.rounded(14, .semibold))
      Spacer()
      Button(button, action: action).primaryButton(compact: true)
    }
    .padding(.leading, 14).padding(.trailing, 8).frame(height: 50)
    .background(Color(nsColor: .quaternarySystemFill), in: RoundedRectangle(cornerRadius: 14))
  }
}

@MainActor private func shortcutLabel(_ code: UInt16, _ modifiers: Set<ShortcutModifier>) -> String {
  (ShortcutModifier.allCases.filter(modifiers.contains).map { KeyNames.name($0.rawValue) } + [KeyNames.name(code)])
    .joined(separator: " + ")
}

private func membership<T: Hashable>(_ value: T, in values: Binding<Set<T>>) -> Binding<Bool> {
  Binding(get: { values.wrappedValue.contains(value) }, set: { on in
    if on { values.wrappedValue.insert(value) } else { values.wrappedValue.remove(value) }
  })
}

private struct ShortcutCaps: View {
  var prefix: [String] = []
  let code: UInt16
  let modifiers: Set<ShortcutModifier>

  var body: some View {
    let keys = prefix + ShortcutModifier.allCases.filter(modifiers.contains).map { KeyNames.name($0.rawValue) }
      + [KeyNames.name(code)]
    ViewThatFits(in: .horizontal) {
      Keycaps(keys: keys)
      Text(keys.joined(separator: " + ")).font(.rounded(12, .semibold)).fixedSize(horizontal: false, vertical: true)
    }
  }
}

private func fieldLabel(_ title: String) -> some View {
  Text(title).font(.rounded(14)).foregroundStyle(.secondary)
}

private func fieldBackground(active: Bool) -> some View {
  let shape = RoundedRectangle(cornerRadius: 11)
  return shape.fill(Color(nsColor: .quaternarySystemFill))
    .overlay(shape.strokeBorder(active ? Color.accentColor : .gray.opacity(0.22)))
}

/// Shows a key and records a new one, or picks one from a menu.
private struct KeyField: View {
  let title: String
  let code: UInt16?
  var prefix: String?
  @Binding var modifiers: Set<ShortcutModifier>
  let recording: Bool
  var choices = true
  let record: () -> Void
  let stop: () -> Void
  let choose: (UInt16) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      fieldLabel(title)
      HStack(spacing: 8) {
        Button { recording ? stop() : record() } label: {
          HStack(spacing: 10) {
            if recording {
              Text("Press a key…").foregroundStyle(.secondary)
            } else if let code {
              ShortcutCaps(prefix: [prefix].compactMap { $0 }, code: code, modifiers: modifiers)
            } else {
              Text("No key yet").foregroundStyle(.secondary)
            }
            Spacer()
            Text(recording ? "Esc to cancel" : code == nil ? "Record" : "Change")
              .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
          }
          .font(.rounded(14, .semibold))
          .padding(.horizontal, 14).frame(height: 48)
          .background(fieldBackground(active: recording))
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain).buttonPointer()
        .accessibilityLabel(recording ? "Recording. Press a key." : "Record \(title)")
        if choices {
          Menu {
            Menu("Held modifiers") {
              ForEach(ShortcutModifier.allCases, id: \.self) { mod in
                Button {
                  stop()
                  let selected = membership(mod, in: $modifiers)
                  selected.wrappedValue.toggle()
                } label: {
                  if modifiers.contains(mod) { Label(KeyNames.name(mod.rawValue), systemImage: "checkmark") }
                  else { Text(KeyNames.name(mod.rawValue)) }
                }
              }
            }
            ForEach(RemappableKeys.groups, id: \.title) { group in
              Section(group.title) {
                ForEach(group.codes, id: \.self) { key in
                  Button(KeyNames.name(key)) { choose(key) }
                }
              }
            }
          } label: {
            Text("Choose").font(.system(size: 12, weight: .semibold))
          }
          .menuStyle(.borderlessButton).fixedSize()
          .padding(.horizontal, 14).frame(height: 48)
          .background(fieldBackground(active: false))
          .buttonPointer()
        }
      }
    }
  }
}

/// Records keys with a local monitor, including modifier keys, which arrive as flag changes.
@MainActor private final class KeyRecorder: ObservableObject {
  @Published private(set) var target: Int?
  private var monitor: Any?
  private weak var app: AppController?

  func record(_ target: Int, app: AppController, set: @escaping (UInt16, Set<ShortcutModifier>) -> Void) {
    stop()
    self.app = app
    self.target = target
    app.recording = true
    // A modifier from recording the first field might still be down when the second opens.
    var ignore = ShortcutModifier.held(in: CGEventFlags(rawValue: UInt64(NSEvent.modifierFlags.rawValue)))
    var pendingModifier: UInt16?
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
      guard let self else { return event }
      let code = event.keyCode
      let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
      let held = ShortcutModifier.held(in: flags)
      ignore.formIntersection(held)
      if event.type == .flagsChanged {
        if code == 57 {
          guard Self.isPress(event) else { return nil }
        } else if Self.isPress(event) {
          pendingModifier = code
          return nil
        } else if pendingModifier != code {
          return nil
        }
        self.stop()
        set(code, [])
      } else {
        let mods = held.subtracting(ignore)
        if event.isARepeat { return nil }
        if code == 53 && mods.isEmpty { self.stop(); return nil }
        guard code < 128 else { return nil }
        self.stop()
        set(code, mods)
      }
      return nil
    }
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    target = nil
    if app?.recording == true { app?.recording = false }
  }

  /// Whether a flag change is a modifier key going down, not up.
  static func isPress(_ event: NSEvent) -> Bool {
    switch event.keyCode {
    case LayerKey.capsLock.keyCode: return true
    case 63: return event.modifierFlags.contains(.function)
    default:
      guard let bit = RemappableKeys.modifierBits[event.keyCode] else { return false }
      return UInt64(event.modifierFlags.rawValue) & bit != 0
    }
  }
}

private struct RemapEditor: View {
  @Binding var draft: RemapDraft
  let isNew: Bool
  let remove: (() -> Void)?
  @EnvironmentObject var app: AppController
  @EnvironmentObject var settings: Settings
  @StateObject private var recorder = KeyRecorder()

  var body: some View {
    let layer = settings.layer
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        KeyField(title: "When you press", code: draft.from, prefix: draft.withLayer ? layer.keycap : nil,
          modifiers: $draft.required, recording: recorder.target == 0,
          record: { record(0) }, stop: recorder.stop, choose: { draft.from = $0; recorder.stop() })
        switchRow("Only while holding \(layer.name)",
          detail: "Otherwise the key works as usual. Needs Accessibility.", isOn: $draft.withLayer)
        KeyField(title: "Send", code: draft.to, modifiers: $draft.sent, recording: recorder.target == 1,
          record: { record(1) }, stop: recorder.stop, choose: { draft.to = $0; recorder.stop() })
        HStack {
          fieldLabel("Also allow")
          Spacer()
          Menu {
            Button("Any modifiers") { draft.allowed = Set(ModifierFamily.allCases) }
            Button("No extra modifiers") { draft.allowed = [] }
            Divider()
            ForEach(ModifierFamily.allCases, id: \.self) { family in
              Toggle(family.rawValue, isOn: membership(family, in: $draft.allowed))
            }
          } label: {
            Text(allowedLabel)
          }
          .fixedSize()
        }
        if isNew && draft.plain {
          switchRow("Swap both ways",
            detail: "Also make the second key act as the first, like swapping ⌘ and ⌥.", isOn: $draft.swap)
        }
        if let remove {
          Button("Remove remap", role: .destructive, action: remove)
            .buttonStyle(.plain).buttonPointer().foregroundStyle(.red).font(.rounded(14, .semibold))
        }
      }
      .padding(.bottom, 30)
      .animation(.smooth(duration: 0.2), value: draft.withLayer)
    }
    .scrollIndicators(.never)
    .onAppear { if draft.from == nil { record(0) } }
    .onDisappear { recorder.stop() }
  }

  private var allowedLabel: String {
    if draft.allowed.isEmpty { return "No extra modifiers" }
    if draft.allowed.count == ModifierFamily.allCases.count { return "Any modifiers" }
    return ModifierFamily.allCases.filter(draft.allowed.contains).map(\.rawValue).joined(separator: ", ")
  }

  private func switchRow(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
    Toggle(isOn: isOn) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.rounded(16))
        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .toggleStyle(.switch).buttonPointer()
  }

  private func record(_ field: Int) {
    recorder.record(field, app: app) { code, modifiers in
      if field == 0 {
        draft.required = modifiers
        draft.from = code
        // A new remap moves straight on to the key it sends.
        if draft.to == nil { record(1) }
      } else {
        draft.sent = modifiers
        draft.to = code
      }
    }
  }
}

private struct SettingsPage: View {
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  @Binding var feedback: ToastMessage?
  @State private var loginStatus = SMAppService.mainApp.status
  @State private var karabiner = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        sectionTitle("Layer")
        Text("Remaps set to “Only while holding” wait for this key.")
          .font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 6)
        HStack(spacing: 8) {
          ForEach(LayerKey.allCases) { layer in
            let selected = settings.layer == layer
            Button { settings.layer = layer } label: {
              Text(selected ? "✓  \(layer.name)" : layer.name)
                .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).frame(height: 32)
                .foregroundStyle(selected ? Color.accentColor : .primary)
                .background(selected ? Color.accentColor.opacity(0.09) : .gray.opacity(0.09), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain).buttonPointer()
            .accessibilityAddTraits(selected ? .isSelected : [])
          }
        }
        .padding(.top, 10)
        Text(layerNote).font(.system(size: 12)).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
        toggle("Hold Control to move by word", detail: "Adds editable shortcuts for K, L and ;.",
          isOn: Binding(get: { settings.hasWordShortcuts }, set: { on in
            settings.setWordShortcuts(on)
            if on && !settings.hasWordShortcuts {
              feedback = ToastMessage(text: "Some word shortcuts already have custom remaps.")
            }
          }))
          .padding(.top, 16)
        if !settings.hasHomeRowArrows {
          Button {
            settings.setHomeRowArrows(true)
            feedback = ToastMessage(text: "Home-row arrows added")
          } label: {
            Label("Add arrows on J K L M", systemImage: "plus")
              .font(.system(size: 12, weight: .semibold))
              .padding(.horizontal, 12).frame(height: 30)
              .background(.gray.opacity(0.10), in: Capsule())
          }
          .buttonStyle(.plain).buttonPointer().padding(.top, 14)
        }
        sectionTitle("General").padding(.top, 26)
        toggle("Open at login", detail: loginStatus == .requiresApproval
          ? "Allow Remapster in System Settings → General → Login Items." : "Start quietly in the menu bar.",
          isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval }, set: setOpenAtLogin))
          .padding(.top, 10)
        if karabiner {
          Label("Karabiner-Elements is running. Quit it, or turn off its rules for the same keys, so keys aren’t remapped twice.",
            systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 12)).foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
        }
        sectionTitle("Permissions").padding(.top, 26)
        Button {
          if !app.accessibilityAllowed { app.allowAccess() }
          app.openAccessibilitySettings()
        } label: {
          HStack(spacing: 13) {
            Image(systemName: "accessibility").frame(width: 34, height: 34)
              .background(.gray.opacity(0.10), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
              Text("Accessibility").font(.rounded(16))
              Text("Needed for keyboard shortcuts and the layer.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            if app.accessibilityAllowed { Circle().fill(.green).frame(width: 6, height: 6) }
            Text(app.accessibilityAllowed ? "Allowed" : "Allow access")
            Image(systemName: "chevron.right").font(.caption)
          }.frame(height: 53).contentShape(Rectangle())
        }.buttonStyle(.plain).buttonPointer()
      }
      .padding(.top, 4).padding(.bottom, 36)
    }
    .scrollIndicators(.never)
    .onAppear {
      karabiner = app.keyboard.karabinerRunning
      loginStatus = SMAppService.mainApp.status
    }
  }

  private var layerNote: String {
    switch settings.layer {
    case .capsLock: "Caps Lock acts as Control in other shortcuts and no longer types capitals."
    case .rightCommand: "Right Command keeps working as Command with every other key."
    case .rightOption: "Right Option keeps working as Option with every other key."
    }
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(title).font(.rounded(15)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
  }

  private func toggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
    Toggle(isOn: isOn) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.rounded(16))
        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .toggleStyle(.switch).buttonPointer()
  }

  private func setOpenAtLogin(_ on: Bool) {
    do {
      if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    } catch {
      feedback = ToastMessage(text: "Couldn’t change Open at login: \(error.localizedDescription)", isError: true)
    }
    loginStatus = SMAppService.mainApp.status
  }
}
