#!/bin/bash
set -eu
contents="FormulaSnip.app/Contents"
res="$contents/Resources"
mkdir -p "$res/model" "$res/Sources" "$contents/Frameworks" "$contents/MacOS"
if ! test -e "$res/AppIcon.icns"; then
  swift Sources/Icon.swift
  iconutil --convert icns AppIcon.iconset --output "$res/AppIcon.icns"
fi
cp Sources/Info.plist "$contents/"
cp model/* "$res/model/"
cp Sources/使用说明.txt "$res/"
cp Sources/* build.sh model-manifest.json "$res/Sources/"
cp ort/LICENSE "$res/ONNX-LICENSE.txt"
cp ort/ThirdPartyNotices.txt "$res/"
cp ThirdParty/Pix2Text-LICENSE.txt "$res/Pix2Text-LICENSE.txt"
cp ort/lib/libonnxruntime.dylib "$contents/Frameworks/libonnxruntime.1.dylib"
codesign --force --sign - "$contents/Frameworks/libonnxruntime.1.dylib"
xcrun clang++ -O3 -std=c++17 -mmacosx-version-min=14 -Iort/include -c Sources/OCR.cpp -o OCR.o
xcrun swiftc -O -target arm64-apple-macosx14.0 -swift-version 5 -import-objc-header Sources/OCR.h Sources/Formula.swift Sources/main.swift OCR.o -Lort/lib -lonnxruntime -lc++ -Xlinker -rpath -Xlinker @executable_path/../Frameworks -o "$contents/MacOS/FormulaSnip"
plutil -lint "$contents/Info.plist"
codesign --force --sign - --identifier local.mac.FormulaSnip "FormulaSnip.app"
codesign --verify --deep --strict --verbose=2 FormulaSnip.app
