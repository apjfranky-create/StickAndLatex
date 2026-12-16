using System.Runtime.InteropServices;

namespace FormulaSnip;

internal sealed class Regions
{
    [StructLayout(LayoutKind.Sequential)]
    private struct Frame { public int X, Y, Right, Bottom; }
    private delegate bool Visitor(IntPtr window, IntPtr parameter);
    [DllImport("user32.dll")] private static extern bool EnumWindows(Visitor visit, IntPtr parameter);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] private static extern IntPtr GetShellWindow();
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr window, out Frame frame);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out Frame frame, int size);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out int value, int size);

    // Enumerate before showing the overlay. Preserve front-to-back order across monitors.
    internal static List<Rectangle> Windows(Rectangle monitor)
    {
        var list = new List<Rectangle>();
        var shell = GetShellWindow();
        EnumWindows((handle, _) =>
        {
            if (handle == shell || !IsWindowVisible(handle) || IsIconic(handle)) return true;
            if (DwmGetWindowAttribute(handle, 14, out int hidden, 4) == 0 && hidden != 0) return true;
            if (DwmGetWindowAttribute(handle, 9, out Frame f, 16) != 0 && !GetWindowRect(handle, out f)) return true;
            var r = Rectangle.Intersect(monitor, Rectangle.FromLTRB(f.X, f.Y, f.Right, f.Bottom));
            r.Offset(-monitor.X, -monitor.Y);
            if (r.Width >= 20 && r.Height >= 16) list.Add(r);
            return true;
        }, IntPtr.Zero);
        return list;
    }

    private readonly record struct Line(int Coordinate, int Start, int End)
    {
        internal bool Spans(int a, int b) => Math.Min(End, b) - Math.Max(Start, a) >= (b - a) * .7;
    }

    private readonly List<Rectangle> windows;
    private readonly List<Rectangle> blocks = [];
    private readonly List<Line> vertical, horizontal;

    internal Regions(Bitmap screen, List<Rectangle> windows)
    {
        this.windows = windows;
        int w = screen.Width, h = screen.Height;
        var gray = Formula.Gray(screen);
        List<Line> Scan(int count, int length, int step, int along)
        {
            var lines = new List<Line>();
            for (int i = 1; i < count; i++)
            {
                int start = -1, end = -1;
                for (int j = 0, k = i * step; j <= length; j++, k += along)
                {
                    if (j < length && Math.Abs(gray[k] - gray[k - step]) >= 5)
                    {
                        if (start < 0) start = j;
                        end = j + 1;
                    }
                    else if (start >= 0 && (j == length || j - end >= 2))
                    {
                        if (end - start >= 24) lines.Add(new Line(i, start, end));
                        start = -1;
                    }
                }
            }
            return lines;
        }
        vertical = Scan(w, h, 1, w);
        horizontal = Scan(h, w, w, 1);

        const int cell = 5;
        int cols = (w + cell - 1) / cell, rows = (h + cell - 1) / cell;
        var occupied = new bool[cols * rows];
        for (int y = 1; y < h; y++)
            for (int x = 1, i = y * w + 1; x < w; x++, i++)
                if (Math.Abs(gray[i] - gray[i - 1]) >= 28 || Math.Abs(gray[i] - gray[i - w]) >= 28)
                    occupied[(y / cell) * cols + x / cell] = true;

        var queue = new Stack<int>();
        for (int seed = 0; seed < occupied.Length; seed++)
        {
            if (!occupied[seed]) continue;
            int l = cols, r = 0, t = rows, b = 0, n = 0;
            queue.Push(seed);
            occupied[seed] = false;
            while (queue.TryPop(out int index))
            {
                int x = index % cols, y = index / cols;
                l = Math.Min(l, x); r = Math.Max(r, x + 1);
                t = Math.Min(t, y); b = Math.Max(b, y + 1);
                n++;
                for (int row = Math.Max(0, y - 3); row <= Math.Min(rows - 1, y + 3); row++)
                    for (int col = Math.Max(0, x - 4); col <= Math.Min(cols - 1, x + 4); col++)
                    {
                        int next = row * cols + col;
                        if (!occupied[next]) continue;
                        occupied[next] = false;
                        queue.Push(next);
                    }
            }
            var box = Rectangle.FromLTRB(l * cell, t * cell, r * cell, b * cell);
            if (n >= 22 && box.Width >= 56 && box.Height is >= 15 and <= 480 &&
                box.Width >= box.Height && n * 300 >= box.Width * box.Height)
                blocks.Add(Rectangle.Inflate(box, 10, 10));
        }
        blocks.Sort((a, b) => (a.Width * a.Height).CompareTo(b.Width * b.Height));
    }

    private static (int, int) Split(List<Line> lines, int start, int end, int crossStart, int crossEnd, int p)
    {
        int min = start, max = end;
        foreach (var line in lines)
        {
            int at = line.Coordinate;
            if (at <= start + 8 || at >= end - 8 || !line.Spans(crossStart, crossEnd)) continue;
            if (at <= p) min = at;
            else { max = at; break; }
        }
        return (min, max);
    }

    internal List<Rectangle> At(Point p)
    {
        var outer = windows.FirstOrDefault(rect => rect.Contains(p));
        if (outer.IsEmpty) return [];
        var targets = new List<Rectangle> { outer };
        for (int i = 0; i < 3; i++)
        {
            var (l, r) = Split(vertical, outer.Left, outer.Right, outer.Top, outer.Bottom, p.X);
            var (t, b) = Split(horizontal, outer.Top, outer.Bottom, outer.Left, outer.Right, p.Y);
            var inner = Rectangle.FromLTRB(l, t, r, b);
            if (inner == outer || inner.Width < 56 || inner.Height < 24) break;
            targets.Add(inner);
            outer = inner;
        }
        var sides = vertical.Where(v => v.Coordinate > outer.Left && v.Coordinate < outer.Right &&
            v.Start <= p.Y && v.End > p.Y).ToArray();
        var cards = new List<Rectangle>();
        foreach (var left in sides.Where(v => v.Coordinate <= p.X).Reverse().Take(6))
            foreach (var right in sides.Where(v => v.Coordinate > p.X).Take(6))
            {
                if (right.Coordinate - left.Coordinate < 48 || Math.Abs(left.Start - right.Start) > 16 ||
                    Math.Abs(left.End - right.End) > 16) continue;
                var across = horizontal.Where(line => line.Spans(left.Coordinate, right.Coordinate));
                var top = across.FirstOrDefault(line => line.Coordinate <= p.Y && Math.Abs(line.Coordinate - left.Start) <= 14);
                var bottom = across.LastOrDefault(line => line.Coordinate > p.Y && Math.Abs(line.Coordinate - left.End) <= 14);
                if (top != default && bottom.Coordinate - top.Coordinate >= 32)
                    cards.Add(Rectangle.FromLTRB(left.Coordinate, top.Coordinate, right.Coordinate, bottom.Coordinate));
            }
        foreach (var card in cards.OrderByDescending(r => r.Width * r.Height))
            if (outer.Contains(card) && (card.Width + 6 < outer.Width || card.Height + 6 < outer.Height))
            { targets.Add(card); outer = card; }
        var content = blocks.FirstOrDefault(r => r.Contains(p) && Rectangle.Inflate(outer, -4, -4).Contains(r));
        if (!content.IsEmpty) targets.Add(content);
        targets.Reverse();
        return targets;
    }
}
