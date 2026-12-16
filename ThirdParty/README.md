# Third-party credits

- [FormulaDrop](https://github.com/hybridIce/FormulaDrop) provided the [model manifest](../model-manifest.json). Its Python recognition pipeline served as a reference. [MIT license](FormulaDrop-LICENSE.txt).
- [Pix2Text MFR 1.5](https://huggingface.co/breezedeus/pix2text-mfr-1.5/tree/1cef9f0bdcd6a4c63df7de1311fb0894593340cc) provides the equation recognition model and tokenizer. [Pix2Text license](Pix2Text-LICENSE.txt).
- [ONNX Runtime 1.32.0](https://github.com/microsoft/onnxruntime/releases/tag/v1.32.0) runs inference locally. macOS uses the native release. Windows uses the [NuGet package](https://www.nuget.org/packages/Microsoft.ML.OnnxRuntime/1.32.0) and managed bindings. Each build includes the runtime license and third-party notices.
- Windows includes [the .NET runtime](https://github.com/dotnet/runtime) and [Windows Forms](https://github.com/dotnet/winforms). See the licenses folder in the extracted ZIP.
