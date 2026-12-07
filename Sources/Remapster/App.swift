import Carbon.HIToolbox
import SwiftUI

@main
enum RemapsterApp {
  @MainActor static func main() {
    let app = NSApplication.shared
    let delegate = AppController()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}

private final class RemapsterWindow: NSWindow {
  override func update() {
    super.update()
    guard !styleMask.contains(.fullScreen) else { return }
    let buttons: [ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
    for (index, type) in buttons.enumerated() {
      guard let button = standardWindowButton(type), let bar = button.superview else { continue }
      let center = NSPoint(x: 31 + CGFloat(index) * 22, y: frame.height - 29.5)
      let point = bar.convert(center, from: nil)
      // AppKit draws a 12-point light inside its 14-point button.
      let rect = NSRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)
      if button.frame != rect {
        button.frame = rect
        button.setBoundsSize(NSSize(width: 14, height: 14))
      }
    }
  }
}

/// A layer key press the practice screen lights up.
struct KeyPulse: Equatable {
  let code: UInt16
  let serial: Int
}

@MainActor final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
  let settings = Settings()
  let keyboard = KeyboardMapping()
  private lazy var engine = LayerEngine { [weak self] code in
    DispatchQueue.main.async { MainActor.assumeIsolated { self?.fired(code) } }
  }
  private var window: NSWindow!
  private var item: NSStatusItem!
  private let pauseItem = NSMenuItem(title: "", action: #selector(togglePaused), keyEquivalent: "")
  private var terminationSignal: DispatchSourceSignal?
  @Published var showingSettings = false
  @Published private(set) var accessibilityAllowed = AXIsProcessTrusted()
  /// True while an editor records a key. Remaps and the layer step aside so the real key comes through.
  @Published var recording = false { didSet { apply() } }
  @Published private(set) var pulse: KeyPulse?
  /// Views showing live key presses. The tap reports presses only while one is on screen.
  var pulseViewers = 0 { didSet { apply() } }

  func applicationDidFinishLaunching(_ notification: Notification) {
    let launchedAtLogin = Self.launchedAtLogin
    buildMenus()
    buildWindow()
    settings.changed = { [weak self] in self?.apply() }
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(self, selector: #selector(frontmostAppChanged),
      name: NSWorkspace.didActivateApplicationNotification, object: nil)
    workspace.addObserver(self, selector: #selector(resync),
      name: NSWorkspace.didWakeNotification, object: nil)
    workspace.addObserver(self, selector: #selector(resync),
      name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
    keyboard.watchKeyboards()
    // `kill` and logout send SIGTERM; quit normally so every key goes back to normal.
    signal(SIGTERM, SIG_IGN)
    let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    termination.setEventHandler { NSApp.terminate(nil) }
    termination.resume()
    terminationSignal = termination
    refreshAccessibility()
    if launchedAtLogin && settings.onboarded {
      NSApp.setActivationPolicy(.accessory)
    } else {
      showWindow()
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    keyboard.apply([])
  }

  func applicationDidBecomeActive(_ notification: Notification) { refreshAccessibility() }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    showWindow()
    return true
  }

  func windowWillClose(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
  }

  @objc private func frontmostAppChanged(_ notification: Notification) {
    // People often grant access in System Settings, then go straight back to typing.
    if !accessibilityAllowed || !engine.isRunning { refreshAccessibility() }
  }

  @objc private func resync() { keyboard.sync() }

  func refreshAccessibility() {
    let allowed = AXIsProcessTrusted()
    if accessibilityAllowed != allowed { accessibilityAllowed = allowed }
    if allowed { engine.start() }
    apply()
  }

  func allowAccess() {
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    refreshAccessibility()
  }

  func openAccessibilitySettings() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
  }

  /// Sends the current settings to the event tap and the keyboards.
  private func apply() {
    let tapActive = settings.enabled && accessibilityAllowed && engine.isRunning
    engine.update(LayerConfig(
      remaps: settings.remaps, layer: settings.layer,
      enabled: tapActive && !recording,
      reportsActivity: pulseViewers > 0))
    keyboard.apply(settings.enabled && !recording ? Self.entries(for: settings, tapActive: tapActive) : [])
    item?.button?.appearsDisabled = !settings.enabled
    item?.button?.toolTip = settings.enabled ? "Remapster is on" : "Remapster is paused"
    pauseItem.title = settings.enabled ? "Pause Remapster" : "Resume Remapster"
  }

  /// Keyboard entries for the remaps without the layer, plus Caps Lock → Right Control when it holds the layer.
  static func entries(for settings: Settings, tapActive: Bool) -> [KeyboardMapping.Entry] {
    let capsLayer = tapActive && settings.capsLockHoldsLayer
    let eventSources = tapActive ? LayerConfig.eventSources(settings.remaps) : []
    var entries = settings.remaps.compactMap { remap -> KeyboardMapping.Entry? in
      guard !remap.needsEventTap, (!eventSources.contains(remap.from) || RemappableKeys.isModifier(remap.to)), !(capsLayer && remap.from == LayerKey.capsLock.keyCode),
        let source = RemappableKeys.usage(remap.from), let destination = RemappableKeys.usage(remap.to)
      else { return nil }
      return KeyboardMapping.Entry(source: source, destination: destination)
    }
    if capsLayer {
      entries.append(KeyboardMapping.Entry(source: KeyboardMapping.capsLock, destination: KeyboardMapping.rightControl))
    }
    return entries
  }

  private func fired(_ code: UInt16) {
    pulse = KeyPulse(code: code, serial: (pulse?.serial ?? 0) &+ 1)
  }

  @objc private func togglePaused() { settings.enabled.toggle() }

  @objc func showWindow() {
    if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    if window.isMiniaturized { window.deminiaturize(nil) }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  private func buildMenus() {
    let menu = NSMenu()
    let application = NSMenuItem()
    menu.addItem(application)
    application.submenu = NSMenu()
    application.submenu?.addItem(
      withTitle: "Quit Remapster", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = NSMenuItem()
    menu.addItem(edit)
    edit.submenu = NSMenu(title: "Edit")
    for (title, selector, key) in [
      ("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
      ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] {
      edit.submenu?.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
    }
    let windowItem = NSMenuItem()
    menu.addItem(windowItem)
    windowItem.submenu = NSMenu(title: "Window")
    windowItem.submenu?.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    NSApp.mainMenu = menu

    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = MenuBarIcon.image
    let status = NSMenu()
    pauseItem.target = self
    status.addItem(pauseItem)
    status.addItem(.separator())
    status.addItem(withTitle: "Open Remapster", action: #selector(showWindow), keyEquivalent: "").target = self
    status.addItem(withTitle: "Quit Remapster", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.menu = status
  }

  private func buildWindow() {
    let root = RootView().environmentObject(self).environmentObject(settings)
    window = RemapsterWindow(
      contentRect: NSRect(origin: .zero, size: RootView.windowSize),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.delegate = self
    window.title = "Remapster"
    window.titleVisibility = .hidden
    // A transparent unified toolbar leaves room for the traffic lights.
    window.toolbarStyle = .unified
    window.toolbar = NSToolbar(identifier: "Remapster")
    window.titlebarSeparatorStyle = .none
    window.titlebarAppearsTransparent = true
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: root.ignoresSafeArea(.container, edges: .top))
    host.sizingOptions = []
    window.contentView = host
    NSLayoutConstraint.activate([
      host.widthAnchor.constraint(greaterThanOrEqualToConstant: RootView.minimumSize.width),
      host.heightAnchor.constraint(greaterThanOrEqualToConstant: RootView.minimumSize.height),
    ])
    window.setContentSize(RootView.windowSize)
    window.center()
  }

  /// Whether macOS opened the app as a login item, so it can start quietly in the menu bar.
  private static var launchedAtLogin: Bool {
    guard let event = NSAppleEventManager.shared().currentAppleEvent,
      event.eventID == AEEventID(kAEOpenApplication)
    else { return false }
    return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
      == OSType(keyAELaunchedAsLogInItem)
  }
}
