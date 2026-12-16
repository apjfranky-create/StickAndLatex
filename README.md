# StickAndLatex

macOS 菜单栏截图工具，应用名为 **FormulaSnip**。按 **⌃⌘M** 框选一块屏幕，再决定是复制图片、贴在屏幕上、保存 PNG，还是识别成 LaTeX。识别离线运行，完成后保留当前应用的焦点。

![从求根公式截图中选择复制、贴图、保存或 LaTeX](docs/selection.png)

## 使用

1. 在鼠标所在的显示器按 **Control + Command + M**，拖动框选。拖动选区可移动，拖动蓝点可调整大小。按 Esc 或右键取消。
2. 点击选区旁的按钮，或用键盘选择操作。

| 操作 | 选区内快捷键 | 结果 |
| --- | --- | --- |
| 复制 | 回车、⌘C 或双击选区 | 按屏幕像素分辨率复制图片 |
| 贴图 | P | 置顶显示，拖动移动，双击关闭，右键复制或保存 |
| 保存 | ⌘S | 选择文件名和位置，保存为 PNG |
| LaTeX | L | 识别公式并复制文本，在目标位置按 ⌘V 或已启用的 ⌃V |

**公式格式**可在菜单栏的「∑ → LaTeX 格式」中设置。默认复制纯源码，例如 `x=\frac{-b\pm\sqrt{b^{2}-4ac}}{2a}`。写 Markdown 时可选独立公式（双美元符号）或行内公式（单美元符号）。**⌃⇧⌘M** 仅对本次截图使用行内格式。通过「重新复制上次公式」可换格式，无需再次识别。

每次只框一个公式，尽量避开正文和编号。小字建议先放大。识别结果可能多出字体或间距命令，请核对复杂分式和上下标。

## 构建与安装

需要 Apple Silicon Mac、macOS 14 或更高版本、Xcode 命令行工具和 Python 3.8+。首次构建需连接 GitHub 和 Hugging Face。

```sh
git clone https://github.com/apjfranky-create/StickAndLatex.git
cd StickAndLatex
./build.sh
./test.sh
open .build/FormulaSnip.app
```

构建脚本会校验 ONNX Runtime 和模型文件的 SHA-256，将依赖缓存到 `.build/cache`，并为应用做本机临时签名。无需 Python 虚拟环境、API Key、Snipaste 或 Obsidian。测试使用本地排版的[示例公式](Tests/equation.tex)，不截取桌面，也不改写剪贴板。

要长期使用，请退出运行中的 FormulaSnip，在 Finder 按 **⇧⌘G** 打开项目下的 `.build` 文件夹，把 `FormulaSnip.app` 拖到「应用程序」后打开。菜单栏的 ∑ 可设置登录时启动。重新构建或更换安装位置后，系统可能要求再次授权。

## 权限与数据

- **截屏**。首次使用时，按系统提示在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」中允许 FormulaSnip。应用仅在触发截图时抓取当前显示器的单帧图像。也可以用系统快捷键 ⌃⇧⌘4 复制图片，再选择「∑ → 识别剪贴板图片」。
- **Control + V**。如菜单中显示「允许用 ⌃V 粘贴公式…」，点击后在「辅助功能」中授权，让应用向前台窗口发送一次 ⌘V。复制公式后出现 ⌃V 提示时，快捷键在 60 秒内有效一次。更换剪贴板内容或重新开始截图会取消它。可在菜单中关闭。普通 ⌘V 无需这项权限。
- **本地处理**。应用不上传图片或公式。贴图和最近一次识别结果保存在内存中，退出即清除。主动保存的文件和系统剪贴板独立保留。识别期间若复制了其他内容，应用会保留新内容。

## 实现与来源

使用 Swift、AppKit 和 ScreenCaptureKit 完成截图、选区、工具条与贴图，使用 C++ 调用 ONNX Runtime 运行 Pix2Text MFR 1.5。初版曾调用 Snipaste 的截图命令，2.0 已改为原生实现。模型清单来自 FormulaDrop。详见[第三方说明与许可](ThirdParty/README.md)。
