#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)-$(uname -m)" != Darwin-arm64 ]]; then
    echo 'Build from a native Apple Silicon terminal on macOS 14 or newer.' >&2
    exit 1
fi
identity_file="$HOME/Library/Application Support/StickAndLatex/signing-identity"
identity="${FORMULASNIP_SIGN_IDENTITY:-}"
if [[ -z "$identity" && -f "$identity_file" ]]; then
    identity="$(cat "$identity_file")"
    if [[ ! "$identity" =~ ^[A-Fa-f0-9]{40}$ ]]; then
        echo "Invalid signing certificate fingerprint in $identity_file" >&2
        exit 1
    fi
fi
if [[ -z "$identity" || "$identity" == "-" ]]; then
    echo 'Ad hoc build. Screen Recording access may need to be granted again after updates.' >&2
    identity="-"
else
    echo 'Signing with the configured keychain identity.'
fi
python3 scripts/fetch.py
app=".build/FormulaSnip.app"
contents="$app/Contents"
res="$contents/Resources"
ort=".build/ort"
rm -rf "$app" "$ort" .build/AppIcon.iconset
mkdir -p "$res/model" "$contents/Frameworks" "$contents/MacOS" "$ort"
tar -xzf .build/cache/onnxruntime-osx-arm64-1.32.0.tgz --strip-components 1 -C "$ort"
(cd .build && xcrun swift ../Sources/Icon.swift)
iconutil -c icns .build/AppIcon.iconset -o "$res/AppIcon.icns"
cp Sources/Info.plist "$contents/"
cp Sources/Help.txt ThirdParty/*-LICENSE.txt "$ort/ThirdPartyNotices.txt" "$res/"
cp "$ort/LICENSE" "$res/ONNX-LICENSE.txt"
cp .build/cache/model/{encoder_model.onnx,decoder_model.onnx,tokenizer.json} "$res/model/"
cp "$ort/lib/libonnxruntime.dylib" "$contents/Frameworks/libonnxruntime.1.dylib"
codesign --force --timestamp=none --sign "$identity" "$contents/Frameworks/libonnxruntime.1.dylib"

xcrun clang++ -O3 -std=c++17 -mmacosx-version-min=14 -I"$ort/include" -c Sources/OCR.cpp -o .build/OCR.o
sources=()
for file in Sources/*.swift; do
    [[ "$file" == Sources/Icon.swift ]] || sources+=("$file")
done
xcrun swiftc -O -target arm64-apple-macosx14.0 -swift-version 5 -import-objc-header Sources/OCR.h \
    "${sources[@]}" .build/OCR.o -L"$ort/lib" -lonnxruntime -lc++ \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks -o "$contents/MacOS/FormulaSnip"
plutil -lint "$contents/Info.plist"
codesign --force --timestamp=none --sign "$identity" --identifier local.mac.FormulaSnip "$app"
codesign --verify --deep --strict --verbose=2 "$app"
echo "Built $app"
