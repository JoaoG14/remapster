import SwiftUI

struct Onboarding: View {
  enum Step: Int { case welcome, setup, layer, access, practice }

  @Binding var step: Int
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// The layer steps only show while the layer is on.
  private var steps: [Step] {
    settings.usesLayer ? [.welcome, .setup, .layer, .access, .practice] : [.welcome, .setup]
  }
  private var current: Step { Step(rawValue: step) ?? .welcome }
  private var animation: Animation { reduceMotion ? .easeOut(duration: 0.14) : .smooth(duration: 0.24) }

  private var stepTransition: AnyTransition {
    guard !reduceMotion else { return .opacity }
    return .asymmetric(
      insertion: .opacity.combined(with: .offset(x: 18)),
      removal: .opacity.combined(with: .offset(x: -12)))
  }

  var body: some View {
    let position = steps.firstIndex(of: current) ?? 0
    VStack(spacing: 0) {
      HStack(spacing: 5) {
        ForEach(steps.indices, id: \.self) { index in
          Capsule().fill(index == position ? Color.primary : .gray.opacity(0.23))
            .frame(width: index == position ? 18 : 6, height: 6)
        }
      }
      .frame(height: 56)
      .animation(reduceMotion ? nil : animation, value: position)
      .animation(reduceMotion ? nil : animation, value: steps.count)
      .accessibilityElement(children: .ignore).accessibilityLabel("Step \(position + 1) of \(steps.count)")
      ZStack {
        VStack(spacing: 0) {
          switch current {
          case .welcome: welcome
          case .setup: SetupStep(next: next)
          case .layer: HowTheLayerWorks(next: next)
          case .access: AccessibilityStep(next: next, later: finish)
          case .practice: PracticeView(finish: finish)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(step)
        .transition(stepTransition)
      }
      .clipped()
      .animation(animation, value: step)
    }
  }

  private var welcome: some View {
    VStack(spacing: 0) {
      Spacer()
      RemapHero().padding(.bottom, 46)
      Text("Welcome to Remapster").font(.rounded(42, .heavy))
      Text("Make any key on your Mac do what you want.")
        .foregroundStyle(.secondary).padding(.top, 2)
      Button("Get started  →", action: next).primaryButton().padding(.top, 27)
      Spacer()
    }
  }

  private func next() {
    guard let index = steps.firstIndex(of: current), index + 1 < steps.count else { return finish() }
    step = steps[index + 1].rawValue
  }

  private func finish() {
    settings.onboarded = true
    step = Step.welcome.rawValue
  }
}

/// A physical key turning into another, cycling through examples.
private struct RemapHero: View {
  private struct Example {
    let key: String
    let label: String
    let symbol: String
    let result: String
    let color: Color
  }

  private static let examples = [
    Example(key: "⇪", label: "caps lock", symbol: "control", result: "Control", color: .orange),
    Example(key: "J", label: "with caps lock", symbol: "arrow.up", result: "Up", color: .blue),
    Example(key: "⌘", label: "left command", symbol: "option", result: "Option", color: .indigo),
    Example(key: "H", label: "with caps lock", symbol: "return", result: "Return", color: .green),
    Example(key: ";", label: "with caps lock", symbol: "delete.left", result: "Delete", color: Color(red: 1, green: 0.23, blue: 0.36)),
  ]

  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var index = 0

  var body: some View {
    let example = Self.examples[index]
    HStack(spacing: 22) {
      source(example).id("source\(index)").transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
      Image(systemName: "arrow.right").font(.system(size: 20, weight: .bold)).foregroundStyle(.tertiary)
      result(example).id("result\(index)").transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
    }
    .frame(height: 96)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Caps Lock becomes Control. Command becomes Option. Caps Lock and J becomes Up.")
    .task {
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1.8))
        guard !Task.isCancelled else { return }
        withAnimation(.smooth(duration: 0.4)) { index = (index + 1) % Self.examples.count }
      }
    }
  }

  private func source(_ example: Example) -> some View {
    let key = RoundedRectangle(cornerRadius: 20, style: .continuous)
    let dark = scheme == .dark
    let top = dark ? Color(red: 0.23, green: 0.31, blue: 0.38) : .white
    let bottom = dark ? Color(red: 0.15, green: 0.21, blue: 0.27) : Color(red: 0.93, green: 0.96, blue: 0.99)
    let rim = dark ? Color(red: 0.32, green: 0.42, blue: 0.51) : Color(red: 0.78, green: 0.86, blue: 0.92)
    let edge = dark ? Color(red: 0.11, green: 0.15, blue: 0.20) : Color(red: 0.76, green: 0.83, blue: 0.89)
    return VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: example.key).font(.rounded(26, .semibold))
      Spacer(minLength: 0)
      Text(verbatim: example.label).font(.rounded(13, .semibold)).lineLimit(1).fixedSize()
    }
    .foregroundStyle(dark ? Color(red: 0.78, green: 0.88, blue: 0.97) : Color(red: 0.22, green: 0.41, blue: 0.52))
    .padding(14)
    .frame(width: 128, height: 88, alignment: .leading)
    .background(LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing), in: key)
    .overlay(key.strokeBorder(rim))
    .padding(.bottom, 7)
    .background(edge, in: key)
    .shadow(color: .black.opacity(0.06), radius: 4, y: 3)
  }

  private func result(_ example: Example) -> some View {
    VStack(spacing: 6) {
      Image(systemName: example.symbol).font(.system(size: 30, weight: .semibold))
      Text(example.result).font(.rounded(13, .bold)).opacity(0.85)
    }
    .foregroundStyle(.white)
    .frame(width: 88, height: 88)
    .background(example.color.gradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .shadow(color: example.color.opacity(0.5), radius: 0, y: 6)
  }
}

private struct SetupStep: View {
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  let next: () -> Void
  @State private var karabiner = false

  var body: some View {
    VStack(spacing: 0) {
      Text("Pick a starting setup").font(.rounded(35, .heavy)).padding(.top, 20)
      Text("Turn on what fits you. You can remap any other key later.")
        .foregroundStyle(.secondary).padding(.top, 4)
      VStack(spacing: 0) {
        option(symbol: "arrow.up.and.down.and.arrow.left.and.right", color: .blue, title: "Arrows on the home row",
          detail: "Hold \(settings.layer.name): J K L M move, H is Return, ; deletes. Your hands stay put.",
          isOn: Binding(get: { settings.hasHomeRowArrows }, set: { on in
            settings.setHomeRowArrows(on)
            settings.setWordShortcuts(on)
          }))
        Divider()
        option(symbol: "command", color: .indigo, title: "Swap Command and Option",
          detail: "For PC keyboards, so ⌘ sits beside the space bar like on a Mac.",
          isOn: Binding(get: { settings.swapsCommandAndOption }, set: settings.setSwapsCommandAndOption))
      }
      .frame(width: 480).padding(.top, 22)
      if karabiner {
        Label("Karabiner-Elements is running. Quit it before you continue so keys aren’t remapped twice.",
          systemImage: "exclamationmark.triangle.fill")
          .font(.system(size: 12)).foregroundStyle(.orange).frame(width: 480, alignment: .leading)
          .padding(.top, 12)
      }
      Button(settings.usesLayer ? "Continue" : "Done", action: next).primaryButton().padding(.top, 24)
      Spacer()
    }
    .onAppear { karabiner = app.keyboard.karabinerRunning }
  }

  private func option(symbol: String, color: Color, title: String, detail: String, isOn: Binding<Bool>) -> some View {
    Toggle(isOn: isOn) {
      HStack(spacing: 13) {
        SymbolIcon(symbol: symbol, color: color)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.rounded(16))
          Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 12)
      }
    }
    .toggleStyle(.switch).buttonPointer()
    .padding(.vertical, 14)
  }
}

private struct HowTheLayerWorks: View {
  @EnvironmentObject var settings: Settings
  let next: () -> Void

  var body: some View {
    let layer = settings.layer
    VStack(spacing: 0) {
      Text("Hold \(layer.name)").font(.rounded(35, .heavy)).padding(.top, 20)
      Text("Your fingers stay on the home row, so your wrist doesn’t twist toward the arrows.")
        .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 420).padding(.top, 4)
      VStack(spacing: 0) {
        row("arrow.up", "Move", "J up, M down, K left, L right",
          keys: [layer.keycap] + [38, 46, 40, 37].map(KeyNames.name))
        Divider()
        row("return", "Return", "Send and confirm without reaching", keys: [layer.keycap, KeyNames.name(4)])
        Divider()
        row("delete.left", "Delete", "Add Control to delete a whole word", keys: [layer.keycap, KeyNames.name(41)])
        Divider()
        row("chevron.right.2", "Select and jump", "Add Shift to select, ⌘ for line edges", keys: ["⇧", "⌘", "⌃"])
      }
      .frame(width: 460).padding(.top, 18)
      Text(layer == .capsLock
        ? "Caps Lock works as Control in every other shortcut. You can change these like any remap."
        : "You can change these like any remap.")
        .font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 14)
      Button("Continue", action: next).primaryButton().padding(.top, 22)
      Spacer()
    }
  }

  private func row(_ symbol: String, _ title: String, _ detail: String, keys: [String]) -> some View {
    HStack(spacing: 13) {
      SymbolIcon(symbol: symbol, color: .blue)
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.rounded(16))
        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
      }
      Spacer()
      Keycaps(keys: keys)
    }
    .frame(height: 58)
    .accessibilityElement(children: .combine)
  }
}

private struct AccessibilityStep: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject var app: AppController
  @EnvironmentObject var settings: Settings
  @State private var requested = false
  let next: () -> Void
  let later: () -> Void

  var body: some View {
    VStack(spacing: 18) {
      Image(systemName: app.accessibilityAllowed ? "checkmark.circle.fill" : "accessibility")
        .font(.system(size: 48, weight: .medium))
        .foregroundStyle(app.accessibilityAllowed ? Color.green : .blue)
        .accessibilityHidden(true)
      Text(app.accessibilityAllowed ? "Accessibility is enabled" : "Allow Accessibility")
        .font(.rounded(32, .heavy))
      Text(app.accessibilityAllowed
        ? "The layer now works in every app."
        : "The layer needs Accessibility to see the keys you press while holding \(settings.layer.name). Single-key remaps work without it.")
        .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 390)
      if app.accessibilityAllowed {
        Button("Continue", action: next).primaryButton()
      } else {
        Button(requested ? "Open Accessibility Settings" : "Allow access") {
          if requested {
            app.openAccessibilitySettings()
          } else {
            requested = true
            app.allowAccess()
          }
        }.primaryButton()
        if requested {
          Text("In System Settings, turn on Remapster under Accessibility.")
            .font(.caption).foregroundStyle(.secondary)
        }
        Button("Set up later", action: later).buttonStyle(.plain).buttonPointer().foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentTransition(.opacity)
    .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: requested)
    .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: app.accessibilityAllowed)
    .task(id: requested && !app.accessibilityAllowed) {
      while requested && !app.accessibilityAllowed && !Task.isCancelled {
        app.refreshAccessibility()
        try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(200))
      }
    }
  }
}

private struct PracticeView: View {
  @EnvironmentObject var settings: Settings
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let finish: () -> Void
  @State private var text = Self.sample
  static let sample = "Keep your hands on on the home row."
  static let goal = "Keep your hands on the home row."

  private var done: Bool {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ") == Self.goal
  }

  var body: some View {
    VStack(spacing: 20) {
      Text(done ? "That’s all there is" : "Try it").font(.rounded(35, .heavy))
      Group {
        if done {
          Text("Remapster stays in the menu bar. Change any key from its window.")
        } else {
          Text("Remove the extra “on”. Hold **\(settings.layer.name)**: **\(KeyNames.name(40))** moves left, **\(KeyNames.name(41))** deletes.")
        }
      }
      .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 480)
      .frame(minHeight: 36, alignment: .top)
      KeyCluster(size: 50).padding(.vertical, 6)
      PracticeField(text: $text)
        .frame(height: 36)
        .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 88)
        .background(Color(nsColor: .quaternarySystemFill), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
          if done {
            RoundedRectangle(cornerRadius: 18).strokeBorder(.green.opacity(0.7), lineWidth: 1.5)
          }
        }
      if done {
        Button("Done", action: finish).primaryButton()
      } else {
        Button("Skip", action: finish).buttonStyle(.plain).foregroundStyle(.secondary).buttonPointer()
          .frame(height: 36)
      }
    }
    .padding(.horizontal, 60).frame(maxWidth: RootView.maxContentWidth)
    .padding(.top, 34).frame(maxHeight: .infinity, alignment: .top)
    .contentTransition(.opacity)
    .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: done)
  }
}

/// An editable sentence with the cursor at the end, for trying the layer.
private struct PracticeField: NSViewRepresentable {
  @Binding var text: String

  func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

  func makeNSView(context: Context) -> NSTextView {
    let view = NSTextView()
    view.string = text
    view.font = .systemFont(ofSize: 22, weight: .medium)
    view.textColor = .labelColor
    view.alignment = .center
    view.isRichText = false
    view.allowsUndo = true
    view.drawsBackground = false
    view.textContainerInset = NSSize(width: 0, height: 4)
    view.setAccessibilityLabel("Practice sentence")
    view.delegate = context.coordinator
    DispatchQueue.main.async {
      view.window?.makeFirstResponder(view)
      view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
    }
    return view
  }

  func updateNSView(_ view: NSTextView, context: Context) {}

  final class Coordinator: NSObject, NSTextViewDelegate {
    @Binding var text: String
    init(text: Binding<String>) { _text = text }

    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      text = view.string
    }
  }
}

/// The layer key beside the home-row keys it changes, in their keyboard positions.
/// Keys light up as you use them.
struct KeyCluster: View {
  @EnvironmentObject var settings: Settings
  @EnvironmentObject var app: AppController
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var size: CGFloat = 62
  @State private var lit: UInt16?
  @State private var layerHeld = false
  @State private var appeared = false
  @State private var monitor: Any?
  /// H J K L ; on the home row.
  private static let home: [UInt16] = [4, 38, 40, 37, 41]
  /// M sits under J and K.
  private static let below: UInt16 = 46

  var body: some View {
    let gap = size * 0.16
    HStack(alignment: .top, spacing: size * 0.3) {
      LayerKeyTile(layer: settings.layer, height: size, pressed: layerHeld)
        .modifier(Entrance(index: 0, appeared: appeared || reduceMotion))
      Image(systemName: "plus").font(.system(size: size * 0.24, weight: .bold)).foregroundStyle(.tertiary)
        .frame(height: size)
        .modifier(Entrance(index: 1, appeared: appeared || reduceMotion))
      VStack(alignment: .leading, spacing: gap) {
        HStack(spacing: gap) {
          ForEach(Array(Self.home.enumerated()), id: \.offset) { index, code in
            tile(code).modifier(Entrance(index: index + 2, appeared: appeared || reduceMotion))
          }
        }
        tile(Self.below).padding(.leading, (size + gap) * 1.5)
          .modifier(Entrance(index: 3, appeared: appeared || reduceMotion))
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Hold \(settings.layer.name). J up, M down, K left, L right, H Return, semicolon Delete.")
    .onAppear {
      appeared = true
      app.pulseViewers += 1
      monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
        layerHeld = UInt64(event.modifierFlags.rawValue) & settings.layer.deviceBit != 0
        return event
      }
    }
    .onDisappear {
      app.pulseViewers -= 1
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }
    .onChange(of: app.pulse) { _, pulse in
      guard let pulse else { return }
      lit = pulse.code
      Task {
        try? await Task.sleep(for: .milliseconds(160))
        if app.pulse == pulse { lit = nil }
      }
    }
  }

  private func tile(_ code: UInt16) -> some View {
    KeyTile(label: KeyNames.name(code),
      sends: settings.remaps.first { $0.withLayer && $0.required.isEmpty && $0.from == code }.map { KeyNames.symbol($0.to) },
      size: size, pressed: lit == code)
  }
}

private struct Entrance: ViewModifier {
  let index: Int
  let appeared: Bool

  func body(content: Content) -> some View {
    content.offset(y: appeared ? 0 : 10).opacity(appeared ? 1 : 0)
      .animation(.smooth(duration: 0.28).delay(0.035 * Double(index)), value: appeared)
  }
}

private struct KeyTile: View {
  @Environment(\.colorScheme) private var scheme
  let label: String
  /// What the key sends with the layer.
  let sends: String?
  let size: CGFloat
  let pressed: Bool

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
    let neutral = scheme == .dark ? Color(white: 0.22) : Color(white: 0.92)
    let depth = size * 0.065
    ZStack(alignment: .topLeading) {
      if let sends {
        shape.fill(Color.blue.gradient)
        Text(verbatim: sends).font(.rounded(size * 0.36, .semibold)).lineLimit(1).minimumScaleFactor(0.4)
          .foregroundStyle(.white).padding(.horizontal, size * 0.08).padding(.top, size * 0.12)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        Text(verbatim: label).font(.rounded(size * 0.19, .bold)).foregroundStyle(.white.opacity(0.78))
          .padding(size * 0.12)
      } else {
        shape.fill(neutral)
        Text(verbatim: label).font(.rounded(size * 0.3, .semibold)).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .frame(width: size, height: size)
    .shadow(color: (sends == nil ? Color.gray : .blue).opacity(0.5), radius: 0, y: pressed ? depth * 0.3 : depth)
    .offset(y: pressed ? depth * 0.7 : 0)
    .scaleEffect(pressed ? 0.97 : 1)
    .animation(.easeOut(duration: pressed ? 0.05 : 0.16), value: pressed)
  }
}

private struct LayerKeyTile: View {
  @Environment(\.colorScheme) private var scheme
  let layer: LayerKey
  let height: CGFloat
  let pressed: Bool

  var body: some View {
    let key = RoundedRectangle(cornerRadius: height * 0.24, style: .continuous)
    let dark = scheme == .dark
    let top = dark ? Color(red: 0.23, green: 0.31, blue: 0.38) : .white
    let bottom = dark ? Color(red: 0.15, green: 0.21, blue: 0.27) : Color(red: 0.93, green: 0.96, blue: 0.99)
    let rim = dark ? Color(red: 0.32, green: 0.42, blue: 0.51) : Color(red: 0.78, green: 0.86, blue: 0.92)
    let edge = dark ? Color(red: 0.11, green: 0.15, blue: 0.20) : Color(red: 0.76, green: 0.83, blue: 0.89)
    let depth = height * 0.09
    VStack(alignment: .leading, spacing: 0) {
      Text(verbatim: layer.symbol).font(.system(size: height * 0.27, weight: .semibold))
      Spacer(minLength: 0)
      Text(layer == .capsLock ? "caps lock" : layer.name.lowercased())
        .font(.rounded(height * 0.2, .semibold)).lineLimit(1).fixedSize()
    }
    .foregroundStyle(dark ? Color(red: 0.78, green: 0.88, blue: 0.97) : Color(red: 0.22, green: 0.41, blue: 0.52))
    .padding(height * 0.17)
    .frame(width: height * (layer == .capsLock ? 1.75 : 2.1), height: height, alignment: .leading)
    .background(LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing), in: key)
    .overlay(key.strokeBorder(rim))
    .offset(y: pressed ? depth * 0.7 : 0)
    .padding(.bottom, depth)
    .background(edge, in: key)
    .shadow(color: .black.opacity(0.06), radius: 4, y: 3)
    .animation(.easeOut(duration: pressed ? 0.05 : 0.16), value: pressed)
  }
}
