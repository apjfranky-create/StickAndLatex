# StickAndLatex

**FormulaSnip** captures and annotates screenshots, pins images on top of other windows, and copies equations as LaTeX. Both desktop apps include the same offline recognition model.

## Download

[**FormulaSnip 2.4.0 for macOS and Windows**](https://github.com/apjfranky-create/StickAndLatex/releases/tag/v2.4.0) includes a ZIP for each platform and SHA-256 checksums. Choose the app ZIP for your computer. The source archives do not include the runtime or model.

| Platform | Get the app | First run |
| --- | --- | --- |
| macOS 14 or later, Apple silicon | [macOS arm64 ZIP](https://github.com/apjfranky-create/StickAndLatex/releases/download/v2.4.0/FormulaSnip-2.4.0-macOS-arm64.zip) | Unzip, move FormulaSnip.app to Applications, and open it. Allow Screen Recording. Click the framed sigma icon in the menu bar. |
| Windows 10/11, x64 | [Windows x64 ZIP](https://github.com/apjfranky-create/StickAndLatex/releases/download/v2.4.0/FormulaSnip-2.4.0-Windows-x64.zip) | Extract the whole folder and run FormulaSnip.exe. Right-click its icon in the notification area, including hidden icons. |

The Mac download uses an ad hoc signature and is not notarized. The Windows executable is unsigned. Your operating system may show a warning. Verify the source and [checksums](https://github.com/apjfranky-create/StickAndLatex/releases/download/v2.4.0/SHA256SUMS.txt) before opening. The Windows ZIP includes the .NET runtime. The OCR engine also requires the [Microsoft Visual C++ x64 runtime](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist?view=msvc-170). If missing, use [Microsoft’s x64 installer](https://aka.ms/vc14/vc_redist.x64.exe).

## Getting started

Press **F1** with your pointer on the display you want to capture. Move over a window, pane, card, or isolated equation. Click the outline or drag a rectangle. Choose the blue magnifier or press **L**, then paste the LaTeX into your editor.

| Action | macOS | Windows |
| --- | --- | --- |
| Capture | F1 | F1 |
| Capture once as inline math | ⌃⇧⌘M | Ctrl+Shift+M |
| Copy image | ⌘C | Ctrl+C |
| Paste into another app | ⌘V | Ctrl+V |
| Save PNG | ⌘S | Ctrl+S |
| Undo / redo | ⌘Z / ⇧⌘Z | Ctrl+Z / Ctrl+Y |

If the Mac keyboard's top row controls brightness, press **Fn–F1**. [Apple’s function key guide](https://support.apple.com/en-us/102439) explains the setting. If another app uses a shortcut, start a capture from the menu bar or tray.

Choose **LaTeX Format**, **Open at Login**, or **Pin Image from Clipboard** from the menu bar or tray. macOS keeps the desktop live until selection and offers optional **Detect UI Controls**. Windows freezes the display at the start of a capture and uses window bounds and image analysis for detection.

The badge near the top-left corner shows the output size in pixels as you hover, drag, or resize. On a 2× Retina display, a 480 × 250 point selection produces a 960 × 500 pixel PNG. When there is no target, the badge reads **Drag to select**.

![FormulaSnip on macOS shows a blue crosshair and a size badge as it finds a single equation inside a window](docs/hover.png)

## Choose a region

| Input | Action |
| --- | --- |
| F1 | Start a capture on the display under the pointer |
| Tab | Switch between the whole window and the detected region |
| ↑ / ↓ or scroll | Expand to a parent region or narrow to a smaller one |
| Click | Select the outlined region and show the toolbar |
| Drag | Draw a new rectangle, move the selection, or resize it using a handle |
| Arrow keys after selecting | Move the crop one pixel at a time. Hold Shift to resize |
| Right-click | Leave the active tool, select again, or exit if there is no selection |
| Esc | Cancel without changing the clipboard |

Window detection uses the front-to-back order of visible windows. The app looks for dividers, paired borders, and clusters of nearby edges. For example, an equation surrounded by whitespace can become a separate target. Use the scroll wheel to select a larger region. Small pointer movements inside that region keep your choice. Closely spaced equations, irregular layouts, and faint edges can confuse detection. Drag to crop manually or, on macOS, enable **Detect UI Controls** in the menu bar to include controls exposed by the app under the pointer.

The screenshot contains the visible pixels within the outline. If another window covers part of the target, that overlap appears in the capture.

## Annotate a screenshot

Press **Tab** before clicking to select the entire window shown above. The toolbar groups drawing tools on the left and output actions on the right.

![A selected window and the compact icon-only toolbar](docs/selection.png)

Choose a tool and drag inside the selection. Click the active icon again or right-click to return to moving the crop. A second row offers colors and sizes where applicable. This preview shows the Windows pen palette under the reference equation.

![Windows toolbar with the pen selected and the color and stroke width controls visible](docs/windows.png)

| Key | Tool | How to use it |
| --- | --- | --- |
| R | Crop | Drag a smaller rectangle inside the existing crop |
| B / O | Rectangle / ellipse | Drag from one corner to the opposite corner |
| A | Arrow | Drag toward the target |
| D / H | Pen / highlighter | Draw a line or mark a passage |
| M | Mosaic | Drag over an area. The three dots set the block size. The solid rectangle covers the area in black |
| T | Text | Click to type or paste text. Return or Enter confirms. Esc discards the draft |
| E | Eraser | Click or drag over a mark to remove the whole annotation |
| Undo / redo shortcuts above | Undo / redo | Step through up to 100 edits and crop changes |

![A circled variable, an arrow, a text annotation, and a blue underline with the pen palette open](docs/markup.png)

Mosaic leaves a coarse version of the pixels visible. Choose the solid black rectangle to completely cover the selected area. Check the edges of the cover before sharing.

![Mosaic obscuring part of a formula, with a separate black cover option](docs/mosaic.png)

## Finish a capture

| Shortcut | Action |
| --- | --- |
| L | Use the blue magnifier to copy the equation as LaTeX |
| Esc | Cancel without saving |
| P | Pin the edited image above other windows |
| ⌘S or Ctrl+S | Save the edited image as a PNG |
| ⌘C, Ctrl+C or Enter | Copy the edited image at screen resolution |

The exported image contains the crop and its annotations. The toolbar, outline, and size badge stay out of the image. You can also double-click to copy when no tool is active. While typing, the usual copy and paste shortcuts act on text.

Use **⌘V** on Mac or **Ctrl+V** on Windows to paste in any compatible app. To float an image you already copied, choose **Pin Image from Clipboard** in the menu bar or tray. This leaves the clipboard intact. Drag a pin to move it, double-click to close it, or right-click to copy or save it.

## Copy equations

The blue magnifier reads the cropped source image. Pen strokes, shapes, and notes are omitted from the recognition input. Mosaic and black covers stay in place. The recognizer also checks for a closed border around the formula and trims it when there is a clear inner margin.

**LaTeX Format** defaults to plain source, such as `x=\frac{-b\pm\sqrt{b^{2}-4ac}}{2a}`. Choose **Inline Math** or **Display Math** to add Markdown math delimiters. Press **⌃⇧⌘M** on Mac or **Ctrl+Shift+M** on Windows for a single inline capture. **Copy Last Formula As** reformats the last result without running recognition again.

Select one equation at a time and leave out equation numbers. Zoom in on small type. Check fractions, subscripts, and spacing before using the result.

## Build and run

### Windows x64

Use Windows 10/11 x64, PowerShell 7, Python 3, and the .NET 10 SDK. From the repository root, run the following command.

```powershell
pwsh -File Windows/build.ps1
```

The script checks the model hashes, restores locked NuGet dependencies, publishes a self-contained desktop app and tests the extracted ZIP against [the reference equation](Tests/equation.png). The archive is written under `.build`. Keep the files in the extracted folder together.

### macOS arm64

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

- **Screen Recording on macOS** allows FormulaSnip to analyze a preview and capture the selected pixels. Allow it under **System Settings → Privacy & Security** and reopen the app if prompted. You can also use **Recognize Formula from Clipboard** with an existing image.
- **Accessibility on macOS** is optional. **Detect UI Controls** uses read-only hit testing for control bounds and hierarchy during capture. Window and visual region detection work without it. FormulaSnip does not remap paste shortcuts.
- **Local processing** keeps images and formulas on your computer. Pins and the last recognized formula are held in memory until you quit. Saved files and the system clipboard are independent. If you copy something else during recognition, FormulaSnip preserves it.

## Implementation

The macOS app uses Swift, AppKit, ScreenCaptureKit, and a C++ inference bridge. The Windows app uses C#, Windows Forms, Win32 global hotkeys, and the ONNX Runtime .NET API. Both run Pix2Text MFR 1.5 locally. The window and region switch follows [Snipaste’s documented Tab shortcut](https://github.com/Snipaste/feedback/wiki/Key-Bindings). The editing workflow draws on [Snipaste’s annotation tools](https://www.snipaste.com/), [Flameshot’s selection controls](https://flameshot.org/docs/guide/key-bindings/), and [kImageAnnotator’s undoable editing model](https://github.com/ksnip/kImageAnnotator/blob/master/src/annotations/core/AnnotationArea.cpp). FormulaSnip runs independently of these tools. See [third-party credits and licenses](ThirdParty/README.md).
