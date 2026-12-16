import Accelerate
import AppKit
import CoreGraphics
import Foundation
import ImageIO

enum Output: Int, CaseIterable {
  case display = 1
  case inline, raw
  var name: String {
    switch self {
    case .display: return "Display Math"
    case .inline: return "Inline Math"
    case .raw: return "LaTeX Source"
    }
  }
  func format(_ latex: String) -> String {
    switch self {
    case .display: return "$$\n\(latex)\n$$"
    case .inline: return "$" + latex.replacingOccurrences(of: "\n", with: " ") + "$"
    case .raw: return latex
    }
  }

  func copy(_ latex: String, to board: NSPasteboard = .general) -> Bool {
    board.clearContents()
    return board.setString(format(latex), forType: .string)
  }
}

struct Problem: LocalizedError {
  let reason: String
  init(_ reason: String) { self.reason = reason }
  var errorDescription: String? { reason }
}
enum Formula {
  private static let empty = Problem("No formula found. Zoom in and select one equation.")
  // The bundled Pix2Text tokenizer uses the GPT byte-to-Unicode alphabet.
  private static func decode(_ ids: ArraySlice<Int32>, in dir: URL) throws -> String {
    let data = try Data(contentsOf: dir.appendingPathComponent("tokenizer.json"))
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    guard let model = json?["model"] as? [String: Any], let vocab = model["vocab"] as? [String: Int]
    else {
      throw Problem("Could not load the formula vocabulary.")
    }
    var table = [UInt32: UInt8]()
    var next: UInt32 = 256
    for b in 0...255 {
      if (33...126).contains(b) || (161...172).contains(b) || (174...255).contains(b) {
        table[UInt32(b)] = UInt8(b)
      } else {
        table[next] = UInt8(b)
        next += 1
      }
    }
    let lookup = Dictionary(uniqueKeysWithValues: vocab.map { (Int32($0.value), $0.key) })
    var bytes = [UInt8]()
    for id in ids {
      guard let token = lookup[id] else { throw empty }
      for scalar in token.unicodeScalars {
        guard let byte = table[scalar.value] else { throw empty }
        bytes.append(byte)
      }
    }
    guard let s = String(bytes: bytes, encoding: .utf8) else { throw empty }
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    for (l, r) in [("$$", "$$"), ("$", "$"), ("\\[", "\\]"), ("\\(", "\\)")]
    where t.hasPrefix(l) && t.hasSuffix(r) && t.count > l.count + r.count {
      t = String(t.dropFirst(l.count).dropLast(r.count)).trimmingCharacters(
        in: .whitespacesAndNewlines)
      break
    }
    guard !t.isEmpty else { throw empty }
    // Only unwrap a single row, retaining true alignment and text environments.
    let left = "\\begin{aligned}"
    let right = "\\end{aligned}"
    if t.hasPrefix(left), t.hasSuffix(right) {
      var row = String(t.dropFirst(left.count).dropLast(right.count)).trimmingCharacters(
        in: .whitespacesAndNewlines)
      if row.hasSuffix("\\\\") {
        row = String(row.dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
      }
      if !row.isEmpty && !row.contains("\\\\") && !row.contains("&") {
        if row.hasPrefix("{") && row.hasSuffix("}") && !row.contains("\\{") && !row.contains("\\}")
        {
          var level = 0
          var whole = true
          for ch in row.dropLast() {
            if ch == "{" { level += 1 }
            if ch == "}" { level -= 1 }
            if level < 1 {
              whole = false
              break
            }
          }
          if whole && level == 1 { row = String(row.dropFirst().dropLast()) }
        }
        t = row
      }
    }
    // Keep literal spaces, spaces in text, and TeX control-word boundaries.
    if t.range(
      of: #"\\(?:text[a-zA-Z]*|mbox|hbox|verb|tag|operatorname|begin|end)\b"#,
      options: .regularExpression) != nil
    {
      return t
    }
    let chars = Array(t)
    var out = ""
    var i = 0
    var word = false
    while i < chars.count {
      let c = chars[i]
      if c.isWhitespace {
        i += 1
        while i < chars.count && chars[i].isWhitespace { i += 1 }
        if word, i < chars.count, chars[i].isLetter { out += " " }
        word = false
      } else if c == "\\" {
        out.append(c)
        i += 1
        word = false
        if i < chars.count && !chars[i].isLetter {
          out.append(chars[i])
          i += 1
        } else {
          while i < chars.count && chars[i].isLetter {
            out.append(chars[i])
            i += 1
            word = true
          }
        }
      } else {
        out.append(c)
        i += 1
        word = false
      }
    }
    return out
  }

  static func recognize(_ data: Data, model: URL) throws -> String {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
      let w = props[kCGImagePropertyPixelWidth] as? Int,
      let h = props[kCGImagePropertyPixelHeight] as? Int,
      w >= 5, h >= 5, max(w, h) <= 16384, w * h <= 32_000_000,
      let original = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { throw Problem("Select a clear image of one formula.") }
    let gray = CGColorSpaceCreateDeviceGray()
    guard
      let bitmap = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: gray,
        bitmapInfo: 0),
      let buffer = bitmap.data?.assumingMemoryBound(to: UInt8.self)
    else { throw empty }
    let bounds = CGRect(x: 0, y: 0, width: w, height: h)
    bitmap.setFillColor(gray: 1, alpha: 1)
    bitmap.fill(bounds)
    bitmap.draw(original, in: bounds)
    var hist = [Int](repeating: 0, count: 256)
    for i in 0..<(w * h) { hist[Int(buffer[i])] += 1 }
    // Estimate paper color from the median. Invert dark mode before trimming.
    var bg = 0
    var count = 0
    for i in 0...255 {
      count += hist[i]
      if count >= w * h / 2 {
        bg = i
        break
      }
    }
    if bg < 128 {
      for i in 0..<(w * h) { buffer[i] = 255 - buffer[i] }
      hist.reverse()
      bg = 255 - bg
    }
    var floor = 0
    var total = 0
    for i in 0...255 {
      total += hist[i]
      if total >= max(4, w * h / 4000) {
        floor = i
        break
      }
    }
    guard bg - floor >= 25 else { throw empty }
    let threshold = bg - max(15, (bg - floor) / 5)
    func inkBounds(_ xs: Range<Int>, _ ys: Range<Int>) -> (Int, Int, Int, Int) {
      var x0 = w
      var x1 = -1
      var y0 = h
      var y1 = -1
      for y in ys {
        for x in xs where Int(buffer[y * w + x]) < threshold {
          x0 = min(x0, x)
          x1 = max(x1, x)
          y0 = min(y0, y)
          y1 = max(y1, y)
        }
      }
      return (x0, x1, y0, y1)
    }
    var (x0, x1, y0, y1) = inkBounds(0..<w, 0..<h)
    // A captured card can include its own rule. Only trim a closed frame
    // with whitespace inside all four edges, never a fraction bar or radical.
    if x1 - x0 > 48 && y1 - y0 > 28 {
      func row(_ y: Int) -> Bool {
        var n = 0
        for x in x0...x1 where Int(buffer[y * w + x]) < threshold { n += 1 }
        return n * 5 > (x1 - x0 + 1) * 4
      }
      func column(_ x: Int) -> Bool {
        var n = 0
        for y in y0...y1 where Int(buffer[y * w + x]) < threshold { n += 1 }
        return n * 5 > (y1 - y0 + 1) * 4
      }
      if row(y0), row(y1), column(x0), column(x1) {
        let limit = min(16, (y1 - y0) / 6)
        var l = x0
        var r = x1
        var t = y0
        var b = y1
        while l - x0 < limit && column(l) { l += 1 }
        while x1 - r < limit && column(r) { r -= 1 }
        while t - y0 < limit && row(t) { t += 1 }
        while y1 - b < limit && row(b) { b -= 1 }
        let inner = inkBounds(l..<(r + 1), t..<(b + 1))
        if inner.0 > l, inner.1 < r, inner.2 > t, inner.3 < b {
          (x0, x1, y0, y1) = inner
        }
      }
    }
    let cw = x1 - x0 + 1
    let ch = y1 - y0 + 1
    guard cw >= 3 && ch >= 3 else { throw empty }
    let margin = max(4, Int((Double(min(cw, ch)) * 0.08).rounded()))
    let stride = cw + 2 * margin
    let rows = ch + 2 * margin
    var padded = [UInt8](repeating: 255, count: stride * rows)
    for y in 0..<ch {
      for x in 0..<cw {
        let v = Int(buffer[(y + y0) * w + x + x0])
        padded[(y + margin) * stride + x + margin] = UInt8(
          clamping: (v - floor) * 255 / (bg - floor))
      }
    }
    let n = 384
    var scaled = [UInt8](repeating: 255, count: n * n)
    let err = padded.withUnsafeMutableBytes { input in
      scaled.withUnsafeMutableBytes { output in
        var a = vImage_Buffer(
          data: input.baseAddress, height: UInt(rows), width: UInt(stride), rowBytes: stride)
        var b = vImage_Buffer(
          data: output.baseAddress, height: UInt(n), width: UInt(n), rowBytes: n)
        return vImageScale_Planar8(&a, &b, nil, vImage_Flags(kvImageHighQualityResampling))
      }
    }
    guard err == kvImageNoError else { throw empty }
    let pixels = scaled.map { Float($0) / 127.5 - 1 }
    var rgb = pixels + pixels + pixels
    var ids = [Int32](repeating: 0, count: 448)
    let length = recognize_tokens(model.path, &rgb, &ids, 448)
    if length == -2 { throw Problem("Formula too long. Try capturing it in sections.") }
    guard length > 0 else { throw empty }
    return try decode(ids.prefix(Int(length)), in: model)
  }
}
