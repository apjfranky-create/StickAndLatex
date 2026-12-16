# StickAndLatex

**FormulaSnip** is a macOS menu bar app for capturing windows, pinning reference images, and copying equations as LaTeX. Recognition runs locally on Apple silicon.

Press **⌃⌘M** to start a capture. A blue crosshair and a dark badge appear immediately. The outline follows the window, pane, or card under the pointer while the desktop stays live and undimmed. Click to select it or drag to draw a rectangle.

The badge near the top-left corner shows the output size in pixels as you hover, drag, or resize. On a 2× Retina display, a 480 × 250 point selection produces a 960 × 500 pixel PNG. When there is no target, the badge reads **Drag to select**.

![A blue crosshair and a size badge appear as FormulaSnip outlines the window under the pointer](docs/hover.png)

## Choose a region

| Input | Action |
| --- | --- |
| Control–Command–M | Start a capture on the display under the pointer |
| Tab | Switch between the whole window and the detected region |
| ↑ / ↓ or scroll | Expand to a parent region or narrow to a smaller one |
| Click | Select the outlined region and show the toolbar |
| Drag | Draw a new rectangle, move the selection, or resize it using a handle |
| Right-click | Select again, or exit if there is no selection |
| Esc | Cancel without changing the clipboard |

Window detection uses the front-to-back order of visible windows. Long dividers and borders identify panes and cards. Low-contrast or irregular layouts can be hard to detect. Drag to crop manually or enable **Detect UI Controls** in the menu bar to include controls exposed by the app under the pointer.

The screenshot contains the visible pixels within the outline. If another window covers part of the target, that overlap appears in the capture.

## Use the toolbar

![The selected window with an icon-only toolbar for LaTeX, cancel, pin, save, and copy](docs/selection.png)

The five icons appear in this order, from left to right.

| Icon | Shortcut | Action |
| --- | --- | --- |
| Magnifier on a blue button | L | Recognize the equation and copy LaTeX |
| Cross | Esc | Cancel |
| Angled pin | P | Keep an image above other windows |
| Arrow into a tray | ⌘S | Save a PNG |
| Overlapping sheets | ⌘C or Return | Copy the image at screen resolution |

Use **⌘V** to paste in any compatible app. The result stays on the system clipboard until replaced. Double-click a selection to copy it. Drag a pin to move it, double-click to close it, or right-click to copy or save it.

## Copy equations

**LaTeX Format** defaults to plain source, such as `x=\frac{-b\pm\sqrt{b^{2}-4ac}}{2a}`. Choose **Inline Math** or **Display Math** to add Markdown math delimiters. Press **⌃⇧⌘M** for a single inline capture. **Copy Last Formula As** reformats the last result without running recognition again.

Select one equation at a time and leave out equation numbers. Zoom in on small type. Check fractions, subscripts, and spacing before using the result.

## Build and run

Use an Apple silicon Mac running macOS 14 or later with Xcode Command Line Tools and Python 3.8 or later. The first build downloads ONNX Runtime and the model from GitHub and Hugging Face, verifies their SHA-256 checksums, and caches them in `.build/cache`.

```sh
git clone https://github.com/apjfranky-create/StickAndLatex.git
cd StickAndLatex
./build.sh
./test.sh
open .build/FormulaSnip.app
```

The build produces a locally signed app. To keep it, quit FormulaSnip, move `.build/FormulaSnip.app` to Applications, and open it there. Select **Open at Login** in the menu bar to start it automatically. Tests use synthetic windows, a [typeset equation](Tests/equation.tex), and a private pasteboard.

### Keep permissions across local updates

For repeat builds, sign each version with the same code-signing identity in your macOS keychain. Set `FORMULASNIP_SIGN_IDENTITY` to its name or certificate fingerprint. Alternatively, put the certificate's 40-character SHA-1 fingerprint in `~/Library/Application Support/StickAndLatex/signing-identity`. The environment variable takes precedence. If the configured identity is unavailable, the build fails.

Without a configured identity the build uses ad hoc signing. [Apple explains why the signature then changes with the build](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). If the screen recording switch appears enabled but macOS still rejects the app after a signing change, quit FormulaSnip, remove its old entry in Screen & System Audio Recording, and add the installed app again. Approve the new identity and reopen the app when prompted.

## Permissions and privacy

- **Screen Recording** allows FormulaSnip to analyze a preview and capture the selected pixels. Allow it under **System Settings → Privacy & Security** and reopen the app if prompted. You can also use **Recognize Formula from Clipboard** with an existing image.
- **Accessibility** is optional. **Detect UI Controls** uses read-only hit testing for control bounds and hierarchy during capture. Window and visual region detection work without it. FormulaSnip does not remap paste shortcuts.
- **Local processing** keeps images and formulas on your Mac. Pins and the last recognized formula are held in memory until you quit. Saved files and the system clipboard are independent. If you copy something else during recognition, FormulaSnip preserves it.

## Implementation

Swift, AppKit, and ScreenCaptureKit handle selection and capture. A C++ bridge runs Pix2Text MFR 1.5 with ONNX Runtime. The window and region switch follows [Snipaste’s documented Tab shortcut](https://github.com/Snipaste/feedback/wiki/Key-Bindings). FormulaSnip runs independently of Snipaste and Obsidian. See [third-party credits and licenses](ThirdParty/README.md).
