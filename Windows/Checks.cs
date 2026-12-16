using System.Drawing.Imaging;

namespace FormulaSnip;

internal static class Checks
{
    // Synthetic input only. No desktop screenshots or user clipboard access.
    internal static int Run(string input, string report)
    {
        using var log = new StreamWriter(report) { AutoFlush = true };
        void Check(bool ok, string name)
        {
            if (!ok) throw new InvalidOperationException(name);
            log.WriteLine("PASS  " + name);
        }
        try
        {
            using var equation = new Bitmap(input);
            using var source = new Bitmap(960, 540, PixelFormat.Format32bppRgb);
            using (var g = Graphics.FromImage(source))
            {
                g.Clear(Color.White);
                // The PNG records 300 dpi. Place physical pixels, independent of the host DPI.
                g.DrawImage(equation, new Rectangle(250, 195, equation.Width, equation.Height),
                    new Rectangle(Point.Empty, equation.Size), GraphicsUnit.Pixel);
            }
            var monitor = new Rectangle(Point.Empty, source.Size);
            var gray = Formula.Gray(source);
            log.WriteLine($"Fixture {equation.Size}, source {source.PixelFormat}, dark pixels {gray.Count(p => p < 128)}");
            var regions = new Regions(source, [monitor]);
            var candidates = regions.At(new Point(456, 260));
            log.WriteLine(string.Join("; ", candidates));
            bool isolated = candidates.Count >= 2 && candidates[0].Width < 590 && candidates[0].Width >= 385;
            Check(gray.Count(p => p < 128) > 2000, "Full resolution 300 dpi PNG");
            var doc = new Document(source);
            doc.Commit(candidates[0]);
            var arrow = new Mark(Tool.Arrow, new Point(400, 240), Color.Red, 1, 1) { End = new Point(540, 255) };
            doc.Commit(doc.Bounds, [arrow]);
            Check(arrow.Hits(new Point(460, 246)), "Arrow hit test");
            using var edited = doc.Render(false);
            using var clean = doc.Render(true);
            Check(!Formula.Gray(edited).SequenceEqual(Formula.Gray(clean)), "Ink included in output and omitted from OCR");
            doc.Step(false);
            Check(doc.Marks.Length == 0 && doc.CanRedo, "Undo");
            doc.Step(true);
            Check(doc.Marks.Length == 1, "Redo");
            var cover = new Mark(Tool.Mosaic, new Point(362, 228), Color.Black, 3, 1) { End = new Point(560, 310) };
            doc.Commit(doc.Bounds, [arrow, cover]);
            using var redacted = doc.Render(true);
            Check(redacted.GetPixel(395 - doc.Bounds.Left, 260 - doc.Bounds.Top).R == 0, "Solid cover retained for recognition");
            var toolbar = new Toolbar { Active = Tool.Pen };
            toolbar.Layout(doc.Bounds, monitor, 1);
            using (var preview = new Bitmap(source))
            {
                using (var g = Graphics.FromImage(preview)) toolbar.Draw(g, Point.Empty, doc);
                preview.Save(Path.ChangeExtension(report, ".png"), ImageFormat.Png);
            }
            Check(monitor.Contains(toolbar.Area), "Toolbar inside screen");
            using var pin = new Pin(edited, new Point(10, 10), a => a());
            Check(pin.TopMost && pin.Width == edited.Width, "Topmost pin");
            using var form = new Capture(source, monitor, monitor, [monitor]);
            Check(form.TopMost && form.Bounds.Size == source.Size, "Capture form");
            Check(Formula.FormatText("x+y", Format.Inline) == "$x+y$" &&
                Formula.FormatText("x+y", Format.Display) == "$$\nx+y\n$$", "LaTeX formats");
            string tex = Formula.Recognize(clean);
            log.WriteLine("Recognized: " + tex);
            // Both variants group the entire radical or fraction. Keep exact checks
            // on the sign, denominator, exponent and all other tokens.
            string root = @"\sqrt{b^{2}-4ac}";
            var expected = new[] { root, "{" + root + "}" }
                .Select(r => @"\frac{-b\pm" + r + "}{2a}")
                .SelectMany(f => new[] { "x=" + f, "x={" + f + "}" });
            Check(expected.Contains(tex), "Offline OCR matches the macOS equation fixture");
            Check(isolated, "Automatic equation detection");
            return 0;
        }
        catch (Exception error) { log.WriteLine(error); return 1; }
    }
}
