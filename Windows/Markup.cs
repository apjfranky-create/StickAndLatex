using System.Drawing.Drawing2D;
using System.Drawing.Imaging;

namespace FormulaSnip;

internal enum Tool { None, Crop, Box, Oval, Arrow, Pen, Highlight, Mosaic, Text, Erase, Undo, Redo, Formula, Cancel, Pin, Save, Copy }

internal sealed class Mark(Tool tool, Point origin, Color color, int size, float scale)
{
    internal readonly Tool Tool = tool;
    internal readonly List<Point> Points = [origin];
    internal string Text = "";
    internal Point End { get => Points[^1]; set { if (Points.Count == 1) Points.Add(value); else Points[^1] = value; } }
    internal Rectangle Rect => Between(Points[0], End);
    internal static Rectangle Between(Point a, Point b) => Rectangle.FromLTRB(
        Math.Min(a.X, b.X), Math.Min(a.Y, b.Y), Math.Max(a.X, b.X), Math.Max(a.Y, b.Y));
    private float Width => scale * (Tool == Tool.Highlight ? new[] { 10, 17, 26 }[size] : new[] { 1.6f, 3, 5 }[size]);
    internal Font LabelFont() => new("Segoe UI", scale * new[] { 14, 19, 27 }[size], FontStyle.Bold, GraphicsUnit.Pixel);
    internal bool Valid => Tool switch
    {
        Tool.Text => !string.IsNullOrWhiteSpace(Text),
        Tool.Pen or Tool.Highlight => true,
        Tool.Arrow => Rect.Width + Rect.Height >= 4,
        _ => Rect.Width >= 3 && Rect.Height >= 3
    };

    private GraphicsPath Shape()
    {
        var path = new GraphicsPath();
        switch (Tool)
        {
            case Tool.Box: path.AddRectangle(Rect); break;
            case Tool.Oval: path.AddEllipse(Rect); break;
            case Tool.Arrow:
                path.AddLine(Points[0], End);
                float angle = MathF.Atan2(End.Y - Points[0].Y, End.X - Points[0].X);
                float length = Math.Min(Width * 3 + 6 * scale, MathF.Sqrt(Rect.Width * Rect.Width + Rect.Height * Rect.Height) * .48f);
                foreach (var delta in new[] { -.52f, .52f })
                {
                    path.StartFigure();
                    path.AddLine(End.X, End.Y, End.X - length * MathF.Cos(angle + delta), End.Y - length * MathF.Sin(angle + delta));
                }
                break;
            default:
                if (Points.Count > 1) path.AddLines(Points.ToArray());
                else path.AddLine(End.X, End.Y, End.X + .1f, End.Y);
                break;
        }
        return path;
    }

    internal bool Hits(Point p)
    {
        if (Tool is Tool.Text or Tool.Mosaic) return Rect.Contains(p);
        using var shape = Shape();
        using var pen = new Pen(Color.Black, Width + 10 * scale);
        return shape.IsOutlineVisible(p, pen);
    }

    internal void Draw(Graphics graphics, Bitmap original)
    {
        if (!Valid) return;
        if (Tool == Tool.Text)
        {
            using var font = LabelFont();
            using var brush = new SolidBrush(color);
            graphics.DrawString(Text, font, brush, Rect, StringFormat.GenericTypographic);
            return;
        }
        if (Tool == Tool.Mosaic)
        {
            var saved = graphics.Save();
            graphics.SmoothingMode = SmoothingMode.None;
            graphics.FillRectangle(Brushes.Black, Rect);
            if (size != 3)
            {
                int block = (int)(scale * new[] { 6, 11, 19 }[size]);
                using var pixels = new Bitmap(Math.Max(1, Rect.Width / block), Math.Max(1, Rect.Height / block));
                using (var g = Graphics.FromImage(pixels))
                {
                    g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                    g.DrawImage(original, new Rectangle(Point.Empty, pixels.Size), Rect, GraphicsUnit.Pixel);
                }
                graphics.InterpolationMode = InterpolationMode.NearestNeighbor;
                graphics.PixelOffsetMode = PixelOffsetMode.Half;
                graphics.DrawImage(pixels, Rect, new Rectangle(Point.Empty, pixels.Size), GraphicsUnit.Pixel);
            }
            graphics.Restore(saved);
            return;
        }
        using var shape = Shape();
        using var pen = new Pen(Tool == Tool.Highlight ? Color.FromArgb(95, color) : color, Width)
        { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round };
        graphics.DrawPath(pen, shape);
    }
}

internal sealed class Document(Bitmap source)
{
    private sealed record Edit(Rectangle Bounds, Mark[] Marks);
    private readonly List<Edit> history = [];
    private int index = -1;
    internal bool CanUndo => index > 0;
    internal bool CanRedo => index + 1 < history.Count;
    internal Rectangle Bounds => index < 0 ? Rectangle.Empty : history[index].Bounds;
    internal Mark[] Marks => index < 0 ? [] : history[index].Marks;

    internal void Clear() { history.Clear(); index = -1; }

    internal void Commit(Rectangle crop, Mark[]? marks = null)
    {
        crop.Intersect(new Rectangle(Point.Empty, source.Size));
        if (crop.Width < 3 || crop.Height < 3) return;
        if (CanRedo) history.RemoveRange(index + 1, history.Count - index - 1);
        history.Add(new Edit(crop, marks ?? Marks));
        if (history.Count > 101) history.RemoveAt(0);
        index = history.Count - 1;
    }

    internal void Step(bool redo)
    {
        if (redo && CanRedo) index++;
        if (!redo && CanUndo) index--;
    }

    internal Bitmap Render(bool formula)
    {
        var result = source.Clone(Bounds, PixelFormat.Format32bppArgb);
        using var g = Graphics.FromImage(result);
        g.TranslateTransform(-Bounds.X, -Bounds.Y);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        foreach (var mark in Marks)
            if (!formula || mark.Tool == Tool.Mosaic) mark.Draw(g, source);
        return result;
    }
}
