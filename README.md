# Remapster

**English** · [Português (Brasil)](README.pt-BR.md)

Remap any key on your Mac. Make Caps Lock an Escape, swap Command and Option on a PC keyboard, or hold a key to get arrows on the home row. Remapster lives in the menu bar, needs no driver, and puts every key back when you quit.

## Run it

Requires macOS 14 or later and Xcode with its command-line tools.

```sh
./Scripts/build-app.sh
open .build/Remapster.app
```

The onboarding offers two starting setups, and you can turn either one off:

- **Swap Command and Option**, for PC keyboards.
- **Caps Lock layer**, below.

If the layer is on, it then asks for **Accessibility** and lets you try the layer on a sample sentence. Close the window with **⌘W**. To turn every remap off for a while, choose **Pause Remapster** in the menu bar.

## Remaps

Click **Add** and record the key or shortcut in **When you press** and **Send**. Hold modifiers as you press the main key, or pick them from **Choose → Held modifiers**. Tap a modifier by itself to remap that key. For two single keys, **Swap both ways** creates both remaps.

**Also allow** controls which additional held modifiers can pass through to the output. Required modifiers are consumed. The matching rule with the most required keys wins, including the layer key. For equally specific rules, the layer takes priority, then the rule allowing fewer extra modifiers, then list order.

Plain key remaps work without permission. Keyboard shortcuts and the layer need Accessibility.

## Layer

Hold the layer key and other keys send something else. Out of the box:

| Hold Caps Lock + | Sends |
| --- | --- |
| J | ↑ Up |
| M | ↓ Down |
| K | ← Left |
| L | → Right |
| H | Return |
| ; | Delete |

Add **Shift** to select or **Command** to jump to the line edge. The three word shortcuts use **Left Control** with K, L, or semicolon and send **Left Option** with the corresponding arrow or Delete. They allow Shift. With Command or Option held, the ordinary layer rule handles the key instead.

Click any row to edit it. In **Settings**, **Hold Control to move by word** adds or removes the three preset rows. Right Command and Right Option are also available as layer keys.

## How it works

1. **Plain remaps** use the per-keyboard key mapping that System Settings → Keyboard → Modifier Keys uses. It applies before any app sees the key. Each keyboard keeps its own Modifier Keys settings, and keyboards you connect later get your remaps too. Pausing or quitting restores every keyboard's previous mapping. macOS also clears the mapping at restart.
2. **The layer** maps Caps Lock to Right Control the same way. An event tap handles layer and global shortcuts. A plain key that shares a source with a shortcut also runs in the tap while Accessibility is available, so a more specific rule can take priority.

Quit Karabiner-Elements, or turn off its matching rules, before using Remapster. Otherwise the same keys are remapped twice. Remapster warns you when Karabiner is running. Like every event tap, the layer pauses in password fields while macOS Secure Input is on.

<details>
<summary>Development</summary>

Run the tests with `swift test`. `REMAPSTER_E2E=1 swift test` adds two tests against the real system:

- It posts real key events through the window server. A recorder tap swallows every test key press, so none reach other apps.
- It applies remaps to the connected keyboards, then restores them.

These tests need Accessibility for the app running them.

To keep the Accessibility permission across rebuilds, sign with the same identity each time:

```sh
git config --local remapster.signingIdentity "Apple Development: Your Name (ID)"
```

</details>

[MIT license](LICENSE)
