using System.Diagnostics;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.ML.OnnxRuntime;

namespace FormulaSnip;

internal static class Formula
{
    internal static string FormatText(string latex, Format mode) => mode switch
    {
        Format.Display => "$$\n" + latex + "\n$$",
        Format.Inline => "$" + latex.ReplaceLineEndings(" ") + "$",
        _ => latex
    };

    internal static byte[] Gray(Bitmap source)
    {
        int w = source.Width, h = source.Height;
        var gray = new byte[checked(w * h)];
        var row = new byte[w * 4];
        // GDI screen copies use BGRX. The fourth byte is undefined for an opaque bitmap.
        bool alpha = Image.IsAlphaPixelFormat(source.PixelFormat);
        var format = alpha ? PixelFormat.Format32bppArgb : PixelFormat.Format32bppRgb;
        var bits = source.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, format);
        try
        {
            for (int y = 0; y < h; y++)
            {
                Marshal.Copy(bits.Scan0 + y * bits.Stride, row, 0, row.Length);
                for (int x = 0, i = 0; x < w; x++, i += 4)
                {
                    int value = (29 * row[i] + 150 * row[i + 1] + 77 * row[i + 2]) >> 8;
                    gray[y * w + x] = (byte)(alpha ? 255 - (255 - value) * row[i + 3] / 255 : value);
                }
            }
        }
        finally { source.UnlockBits(bits); }
        return gray;
    }

    private static float[] Input(Bitmap bitmap)
    {
        int w = bitmap.Width, h = bitmap.Height;
        if (w < 5 || h < 5 || Math.Max(w, h) > 16384 || (long)w * h > 32000000)
            throw new InvalidDataException("Select one clear equation.");
        var gray = Gray(bitmap);
        int[] counts = new int[256];
        foreach (var g in gray) counts[g]++;
        int Quantile(int n)
        {
            for (int i = 0; i < 256; i++) if ((n -= counts[i]) <= 0) return i;
            return 255;
        }
        int paper = Quantile(gray.Length / 2);
        if (paper < 128)
        {
            Array.Reverse(counts);
            paper = 255 - paper;
            for (int i = 0; i < gray.Length; i++) gray[i] = (byte)(255 - gray[i]);
        }
        int ink = Quantile(Math.Max(4, gray.Length / 4000));
        if (paper - ink < 25) throw new InvalidDataException("No formula found. Try a tighter selection.");
        int cutoff = paper - Math.Max(15, (paper - ink) / 5);
        Rectangle Trim(Rectangle area)
        {
            int l = w, t = h, r = 0, b = 0;
            for (int y = area.Top; y < area.Bottom; y++)
                for (int x = area.Left; x < area.Right; x++)
                {
                    if (gray[y * w + x] >= cutoff) continue;
                    l = Math.Min(l, x); r = Math.Max(r, x + 1);
                    t = Math.Min(t, y); b = Math.Max(b, y + 1);
                }
            return Rectangle.FromLTRB(l, t, r, b);
        }
        var box = Trim(new Rectangle(0, 0, w, h));
        // Only remove a complete border with an unmarked inner margin.
        for (int d = 1; d <= 12 && box.Width > 48 && box.Height > 28; d++)
        {
            int Row(int y) => Enumerable.Range(box.Left, box.Width).Count(x => gray[y * w + x] < cutoff);
            int Col(int x) => Enumerable.Range(box.Top, box.Height).Count(y => gray[y * w + x] < cutoff);
            if (Math.Min(Row(box.Top), Row(box.Bottom - 1)) < box.Width * .8 ||
                Math.Min(Col(box.Left), Col(box.Right - 1)) < box.Height * .8) break;
            var inside = Rectangle.Inflate(box, -d, -d);
            var trimmed = Trim(inside);
            if (Rectangle.Inflate(inside, -1, -1).Contains(trimmed)) { box = trimmed; break; }
        }
        if (box.Width < 3 || box.Height < 3) throw new InvalidDataException("No formula found.");
        int pad = Math.Max(4, (int)Math.Round(.08 * Math.Min(box.Width, box.Height)));
        using var padded = new Bitmap(box.Width + 2 * pad, box.Height + 2 * pad);
        using (var g = Graphics.FromImage(padded)) g.Clear(Color.White);
        var bits = padded.LockBits(new Rectangle(pad, pad, box.Width, box.Height), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        try
        {
            int[] row = new int[box.Width];
            for (int y = 0; y < box.Height; y++)
            {
                for (int x = 0; x < box.Width; x++)
                {
                    int grayValue = gray[(box.Y + y) * w + box.X + x];
                    int v = Math.Clamp((grayValue - ink) * 255 / (paper - ink), 0, 255);
                    row[x] = v * 0x010101 | unchecked((int)0xFF000000);
                }
                Marshal.Copy(row, 0, bits.Scan0 + y * bits.Stride, row.Length);
            }
        }
        finally { padded.UnlockBits(bits); }
        using var resized = new Bitmap(384, 384);
        using (var g = Graphics.FromImage(resized))
        {
            g.Clear(Color.White);
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.Half;
            g.DrawImage(padded, 0, 0, 384, 384);
        }
        var pixels = Gray(resized);
        var rgb = new float[3 * pixels.Length];
        for (int i = 0; i < rgb.Length; i++) rgb[i] = pixels[i % pixels.Length] / 127.5f - 1;
        return rgb;
    }

    internal static string Recognize(Bitmap image)
    {
        string model = Path.Combine(AppContext.BaseDirectory, "model");
        var rgb = Input(image);
        using var options = new SessionOptions { IntraOpNumThreads = 3, InterOpNumThreads = 1 };
        using var encoder = new InferenceSession(Path.Combine(model, "encoder_model.onnx"), options);
        using var decoder = new InferenceSession(Path.Combine(model, "decoder_model.onnx"), options);
        using var run = new RunOptions();
        using var pixelValues = OrtValue.CreateTensorValueFromMemory(rgb, [1, 3, 384, 384]);
        using var encoded = encoder.Run(run, ["pixel_values"], [pixelValues], ["last_hidden_state"]);
        var ids = new long[449];
        ids[0] = 1;
        var watch = Stopwatch.StartNew();
        for (int i = 1; i < ids.Length && watch.Elapsed.TotalSeconds < 20; i++)
        {
            using var input = OrtValue.CreateTensorValueFromMemory(ids[..i], [1, i]);
            using var prediction = decoder.Run(run, ["input_ids", "encoder_hidden_states"], [input, encoded.First()], ["logits"]);
            var logits = prediction.First().GetTensorDataAsSpan<float>()[^1868..];
            int token = 0;
            for (int j = 1; j < logits.Length; j++) if (logits[j] > logits[token]) token = j;
            if (token == 2 && i > 1) return Decode(ids[1..i], model);
            if (token < 5) throw new InvalidDataException("No clear formula found.");
            ids[i] = token;
        }
        throw new InvalidDataException("Formula too long. Select a smaller region.");
    }

    private static string Decode(long[] ids, string model)
    {
        using var doc = JsonDocument.Parse(File.ReadAllBytes(Path.Combine(model, "tokenizer.json")));
        var vocab = doc.RootElement.GetProperty("model").GetProperty("vocab").EnumerateObject()
            .ToDictionary(p => p.Value.GetInt64(), p => p.Name);
        var bytes = new Dictionary<char, byte>();
        int next = 256;
        for (int b = 0; b < 256; b++)
            bytes[(char)(b is >= 33 and <= 126 or >= 161 and <= 172 or >= 174 ? b : next++)] = (byte)b;
        string text = Encoding.UTF8.GetString(ids.SelectMany(id => vocab[id]).Select(c => bytes[c]).ToArray()).Trim();
        foreach (var (open, close) in new[] { ("$$", "$$"), ("$", "$"), (@"\[", @"\]"), (@"\(", @"\)") })
            if (text.StartsWith(open) && text.EndsWith(close) && text.Length > open.Length + close.Length)
            { text = text[open.Length..^close.Length].Trim(); break; }
        var aligned = Regex.Match(text, @"^\\begin\{aligned\}\s*(.*?)\s*\\end\{aligned\}$", RegexOptions.Singleline);
        if (aligned.Success)
        {
            var row = Regex.Replace(aligned.Groups[1].Value, @"\\\\\s*$", "").Trim();
            if (!row.Contains(@"\\") && !row.Contains('&') && row.Length > 0) text = row;
        }
        if (!Regex.IsMatch(text, @"\\(?:text\w*|mbox|hbox|verb|tag|operatorname|begin|end)\b"))
            text = Regex.Replace(text, @"(\\[A-Za-z]+)\s+(?=[A-Za-z])|\\ |[\s]+",
                m => m.Groups[1].Success ? m.Groups[1].Value + " " : m.Value == @"\ " ? m.Value : "");
        if (text.Length == 0) throw new InvalidDataException("No formula found.");
        return text;
    }
}
