#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -f .build/OCR.o || ! -d .build/FormulaSnip.app ]]; then ./build.sh; fi
xcrun swiftc -target arm64-apple-macosx14.0 -swift-version 5 -import-objc-header Sources/OCR.h \
    Sources/{Selection,Markup,EditorControls,Capture,CaptureFeedback,Pin,Formula,Snap}.swift Tests/main.swift .build/OCR.o \
    -L.build/ort/lib -lonnxruntime -lc++ -Xlinker -rpath -Xlinker @executable_path/FormulaSnip.app/Contents/Frameworks \
    -o .build/tests
.build/tests
