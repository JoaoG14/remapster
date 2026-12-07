import SwiftUI

extension Font {
  static func rounded(_ size: CGFloat, _ weight: Weight = .bold) -> Font {
    .system(size: size, weight: weight, design: .rounded)
  }
}

/// A white symbol on a colored circle, like AI Shortcuts' action icons.
struct SymbolIcon: View {
  let symbol: String
  let color: Color
  var size: CGFloat = 34

  var body: some View {
    Image(systemName: symbol).font(.system(size: size * 0.45, weight: .semibold))
      .foregroundStyle(.white)
      .frame(width: size, height: size).background(color, in: Circle())
      .accessibilityHidden(true)
  }
}

/// A row of small keyboard keys, like ⇪ J.
struct Keycaps: View {
  @Environment(\.colorScheme) private var scheme
  let keys: [String]

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 6)
    let dark = scheme == .dark
    let face = dark ? Color(white: 0.20) : Color(red: 0.98, green: 0.98, blue: 0.984)
    let rim = dark ? Color(white: 0.30) : Color(red: 0.886, green: 0.890, blue: 0.902)
    let edge = dark ? Color(white: 0.10) : Color(red: 0.843, green: 0.851, blue: 0.867)
    HStack(spacing: 4) {
      ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
        Text(verbatim: key)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(dark ? Color(white: 0.84) : Color(red: 0.40, green: 0.41, blue: 0.44))
          .padding(.horizontal, 7)
          .frame(minWidth: 24).frame(height: 23)
          .background(face, in: shape)
          .overlay(shape.strokeBorder(rim))
          .padding(.bottom, 1)
          .background(edge, in: shape)
      }
    }.fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(keys.joined(separator: " "))
  }
}

private struct PrimaryButton: ButtonStyle {
  @Environment(\.colorScheme) private var scheme
  var compact = false

  func makeBody(configuration: Configuration) -> some View {
    let fill = scheme == .dark ? Color.white : Color.primary.opacity(0.92)
    return configuration.label.font(.rounded(14, .bold))
      .padding(.horizontal, compact ? 15 : 19).frame(height: compact ? 32 : 36)
      .foregroundStyle(scheme == .dark ? Color.black : .white)
      .background(fill.opacity(configuration.isPressed ? 0.76 : 1), in: Capsule())
      .contentShape(Capsule())
  }
}

extension View {
  func primaryButton(compact: Bool = false) -> some View {
    buttonStyle(PrimaryButton(compact: compact)).buttonPointer()
  }

  /// Pointing hand on hover.
  func buttonPointer() -> some View { modifier(ButtonPointer()) }
}

private struct ButtonPointer: ViewModifier {
  @Environment(\.isEnabled) private var enabled

  @ViewBuilder func body(content: Content) -> some View {
    if #available(macOS 15, *) {
      content.pointerStyle(enabled ? .link : nil)
    } else {
      content.background {
        if enabled { CursorArea().accessibilityHidden(true) }
      }
    }
  }
}

private struct CursorArea: NSViewRepresentable {
  final class CursorView: NSView {
    override func resetCursorRects() {
      super.resetCursorRects()
      addCursorRect(visibleRect, cursor: .pointingHand)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }

  func makeNSView(context: Context) -> CursorView { CursorView() }
  func updateNSView(_ view: CursorView, context: Context) {}
}

struct ToastMessage: Identifiable, Equatable {
  let id = UUID()
  let text: String
  var isError = false
}

extension View {
  func toast(_ message: Binding<ToastMessage?>, alignment: Alignment = .top) -> some View {
    modifier(ToastOverlay(message: message, alignment: alignment))
  }
}

private struct ToastOverlay: ViewModifier {
  @Binding var message: ToastMessage?
  let alignment: Alignment
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .overlay(alignment: alignment) {
        if let message {
          Label {
            Text(message.text).fixedSize(horizontal: false, vertical: true)
          } icon: {
            Image(systemName: message.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
              .foregroundStyle(message.isError ? Color.red : Color.green)
              .accessibilityHidden(true)
          }
          .font(.rounded(13, .semibold))
          .lineLimit(2)
          .padding(.horizontal, 13).padding(.vertical, 7)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
          .frame(maxWidth: 460)
          .allowsHitTesting(false)
          .transition(.opacity)
        }
      }
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: message?.id)
      .task(id: message?.id) {
        guard let current = message else { return }
        AccessibilityNotification.Announcement(current.text).post()
        do { try await Task.sleep(for: .seconds(current.isError ? 5 : 2.5)) } catch { return }
        if message?.id == current.id { message = nil }
      }
  }
}

/// The keycap shown in the menu bar, matching the app icon.
enum MenuBarIcon {
  static let image: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
      NSColor.black.set()
      let cap = NSBezierPath(roundedRect: NSRect(x: 0.75, y: 1.5, width: 16.5, height: 15), xRadius: 4.25, yRadius: 4.25)
      cap.append(NSBezierPath(roundedRect: NSRect(x: 2.25, y: 3, width: 13.5, height: 10.5), xRadius: 2.75, yRadius: 2.75))
      cap.windingRule = .evenOdd
      cap.fill()
      // Two arrows passing each other: one key becomes another.
      let arrows = NSBezierPath()
      arrows.move(to: NSPoint(x: 5.6, y: 6.4)); arrows.line(to: NSPoint(x: 12.4, y: 6.4))
      arrows.move(to: NSPoint(x: 10.5, y: 4.6)); arrows.line(to: NSPoint(x: 12.4, y: 6.4)); arrows.line(to: NSPoint(x: 10.5, y: 8.2))
      arrows.move(to: NSPoint(x: 12.4, y: 10.2)); arrows.line(to: NSPoint(x: 5.6, y: 10.2))
      arrows.move(to: NSPoint(x: 7.5, y: 8.4)); arrows.line(to: NSPoint(x: 5.6, y: 10.2)); arrows.line(to: NSPoint(x: 7.5, y: 12))
      arrows.lineWidth = 1.4
      arrows.lineCapStyle = .round
      arrows.lineJoinStyle = .round
      arrows.stroke()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Remapster"
    return image
  }()
}
