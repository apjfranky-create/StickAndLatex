using System.Drawing.Drawing2D;

namespace FormulaSnip;

internal sealed class Toolbar
{
    internal static readonly Color Blue = Color.FromArgb(13, 106, 235);
    internal static readonly Color Ink = Color.FromArgb(24, 34, 49);
    internal static readonly Color[] Colors = [Color.FromArgb(242, 45, 56), Color.Gold, Color.MediumSeaGreen, Blue, Color.Black, Color.White];
    internal Tool Active;
    internal int ColorIndex, Thickness = 1;
    internal bool Solid;
    internal Rectangle Area;
    private readonly List<(Rectangle Rect, Tool Tool, int Style)> buttons = [];
    internal const int NoStyle = -1;

    internal (Tool Tool, int Style) Hit(Point point)
    {
        foreach (var b in buttons) if (b.Rect.Contains(point)) return (b.Tool, b.Style);
        return (Tool.None, NoStyle);
    }

    internal static void Round(Graphics g, Brush brush, RectangleF rect, float r)
    {
        using var path = new GraphicsPath();
        float d = Math.Min(r * 2, Math.Min(rect.Width, rect.Height));
        path.AddArc(rect.Left, rect.Top, d, d, 180, 90);
        path.AddArc(rect.Right - d, rect.Top, d, d, 270, 90);
        path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
        path.AddArc(rect.Left, rect.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        g.FillPath(brush, path);
    }

    internal void Layout(Rectangle selection, Rectangle safe, float scale)
    {
        buttons.Clear();
        Area = Rectangle.Empty;
        if (selection.IsEmpty) return;
        int cell = Math.Min((int)Math.Round(29 * scale), (safe.Width - 12) / 17);
        int pad = Math.Max(2, cell / 8);
        int width = 16 * cell + 5 * pad, height = cell + pad * 2;
        int gap = (int)(10 * scale);
        bool style = Active is >= Tool.Box and <= Tool.Text;
        int total = style ? height * 2 + pad : height;
        int x = Math.Clamp(selection.Right - width, safe.Left, Math.Max(safe.Left, safe.Right - width));
        int y = selection.Bottom + gap;
        bool above = y + total > safe.Bottom && selection.Top - gap - total >= safe.Top;
        if (above) y = selection.Top - gap - height;
        else if (y + total > safe.Bottom) y = safe.Bottom - gap - total;
        Area = new Rectangle(x, y, width, height);
        int left = x + pad;
        for (var tool = Tool.Crop; tool <= Tool.Copy; tool++)
        {
            if (tool is Tool.Undo or Tool.Formula or Tool.Cancel) left += pad;
            buttons.Add((new Rectangle(left, y + pad, cell, cell), tool, NoStyle));
            left += cell;
        }
        if (!style) return;
        int count = Active == Tool.Mosaic ? 4 : 9;
        int offset = Math.Clamp(((int)Active - 1 - count / 2) * cell, 0, width - cell * count - 2 * pad);
        int second = y + (above ? -1 : 1) * (height + pad);
        for (int i = 0; i < count; i++)
            buttons.Add((new Rectangle(x + offset + pad + i * cell, second + pad, cell, cell), Tool.None,
                Active == Tool.Mosaic ? i + 6 : i));
        Area = Rectangle.Union(Area, new Rectangle(x, second, width, height));
    }

    internal void Draw(Graphics g, Point hover, Document doc)
    {
        if (buttons.Count == 0) return;
        int pad = Math.Max(2, buttons[0].Rect.Width / 8);
        using var shadow = new SolidBrush(Color.FromArgb(65, Color.Black));
        using var tint = new SolidBrush(Color.FromArgb(213, 231, 255));
        using var blue = new SolidBrush(Blue);
        foreach (var row in buttons.GroupBy(b => b.Rect.Top))
        {
            var bar = Rectangle.Inflate(Rectangle.Union(row.First().Rect, row.Last().Rect), pad, pad);
            Round(g, shadow, Rectangle.Inflate(bar, 1, 1), 9);
            Round(g, Brushes.WhiteSmoke, bar, 8);
        }
        foreach (var (rect, tool, style) in buttons)
        {
            bool disabled = tool == Tool.Undo && !doc.CanUndo || tool == Tool.Redo && !doc.CanRedo;
            bool primary = tool == Tool.Formula;
            bool chosen = style == NoStyle ? tool == Active : style < 6 ? style == ColorIndex :
                style == (Solid && Active == Tool.Mosaic ? 9 : 6 + Thickness);
            bool over = rect.Contains(hover) && !disabled;
            if (primary || chosen || over)
                Round(g, primary ? blue : chosen ? tint : Brushes.Gainsboro, Rectangle.Inflate(rect, -1, -1), 6);
            var state = g.Save();
            g.TranslateTransform(rect.Left + rect.Width / 2f, rect.Top + rect.Height / 2f);
            g.ScaleTransform(rect.Width / 29f, rect.Height / 29f);
            Color ink = primary ? Color.White : disabled ? Color.Silver : chosen ? Blue : Ink;
            using var pen = new Pen(ink, 1.65f) { LineJoin = LineJoin.Round, StartCap = LineCap.Round, EndCap = LineCap.Round };
            using var fill = new SolidBrush(ink);
            if (style >= 0)
            {
                float d = style < 6 ? 12 : 4 + 4 * (style - 6);
                using var swatch = new SolidBrush(style < 6 ? Colors[style] : ink);
                if (style == 9) g.FillRectangle(Brushes.Black, -8, -5, 16, 10);
                else { g.FillEllipse(swatch, -d / 2, -d / 2, d, d); g.DrawEllipse(Pens.Silver, -d / 2, -d / 2, d, d); }
            }
            else Icon(g, pen, fill, tool);
            g.Restore(state);
        }
    }

    private static void Icon(Graphics g, Pen pen, Brush fill, Tool tool)
    {
        void Line(params Point[] points) => g.DrawLines(pen, points);
        switch (tool)
        {
            case Tool.Crop:
                Line(new(-5, -8), new(-5, 5), new(8, 5)); Line(new(-8, -5), new(5, -5), new(5, 8)); break;
            case Tool.Box: g.DrawRectangle(pen, -7, -5, 14, 10); break;
            case Tool.Oval: g.DrawEllipse(pen, -7, -7, 14, 14); break;
            case Tool.Arrow: Line(new(-6, 6), new(6, -6), new(6, 1)); Line(new(6, -6), new(-1, -6)); break;
            case Tool.Pen: g.FillPolygon(fill, new Point[] { new(-7, 7), new(-6, 3), new(4, -7), new(7, -4), new(-3, 6) }); break;
            case Tool.Highlight:
                Line(new(-6, 4), new(-4, 0), new(3, -7), new(7, -3), new(0, 4), new(-6, 4));
                Line(new(-7, 7), new(6, 7)); break;
            case Tool.Mosaic:
                for (int i = 0; i < 16; i++) if ((i + i / 4) % 2 == 0) g.FillRectangle(fill, -8 + i % 4 * 4, -8 + i / 4 * 4, 4, 4);
                g.DrawRectangle(pen, -8, -8, 16, 16); break;
            case Tool.Text:
                Line(new(-7, -6), new(7, -6), new(7, 4), new(0, 4), new(-4, 8), new(-4, 4), new(-7, 4), new(-7, -6));
                Line(new(-4, -2), new(4, -2)); Line(new(-4, 1), new(2, 1)); break;
            case Tool.Erase:
                Line(new(-7, 2), new(2, -7), new(7, -2), new(-2, 7), new(-7, 2));
                Line(new(-3, -2), new(2, 3)); Line(new(-2, 7), new(7, 7)); break;
            case Tool.Undo:
            case Tool.Redo:
                if (tool == Tool.Redo) g.ScaleTransform(-1, 1);
                Line(new(-3, -7), new(-7, -3), new(-3, 1)); Line(new(-7, -3), new(2, -3));
                g.DrawArc(pen, -3, -3, 10, 9, -90, 180); Line(new(2, 6), new(-2, 6)); break;
            case Tool.Formula:
                g.DrawEllipse(pen, -8, -8, 12, 12); Line(new(3, 3), new(8, 8));
                Line(new(-2, -5), new(-2, 1)); Line(new(-5, -2), new(1, -2)); break;
            case Tool.Cancel: Line(new(-6, -6), new(6, 6)); Line(new(-6, 6), new(6, -6)); break;
            case Tool.Pin:
                g.RotateTransform(42);
                g.FillPolygon(fill, new Point[] { new(-5, -8), new(5, -8), new(3, -6), new(3, -1), new(6, 2), new(-6, 2), new(-3, -1), new(-3, -6) });
                Line(new(0, 2), new(0, 9)); break;
            case Tool.Save:
                Line(new(-7, 0), new(-7, 7), new(7, 7), new(7, 0)); Line(new(0, -8), new(0, 3));
                Line(new(-4, -1), new(0, 3), new(4, -1)); break;
            case Tool.Copy:
                Line(new(-3, -4), new(-3, -8), new(7, -8), new(7, 4), new(3, 4)); g.DrawRectangle(pen, -7, -4, 10, 12); break;
        }
    }
}
