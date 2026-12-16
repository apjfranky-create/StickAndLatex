using System.Drawing.Drawing2D;

namespace FormulaSnip;

internal sealed class Capture : Form
{
    private readonly Bitmap image;
    private readonly Rectangle monitor, safe;
    private readonly Document doc;
    private readonly Toolbar bar = new();
    private readonly Regions regions;
    private List<Rectangle> targets = [];
    private int level;
    private bool fullWindow;
    private Point pointer, down;
    private Rectangle dragBounds;
    private int grip = -1;
    private bool pressed, moving;
    private Mark? draft;
    private List<Mark>? remaining;
    private TextBox? editor;
    private readonly Dictionary<Tool, (int Color, int Size)> styles = [];
    private float ScaleFactor => DeviceDpi / 96f;
    private Rectangle Preview => targets.Count == 0 ? Rectangle.Empty : targets[fullWindow ? ^1 : new Index(level)];
    private Rectangle Selection => moving ? dragBounds : doc.Bounds;
    internal Output Result { get; private set; } = Output.Cancel;
    internal Rectangle GlobalBounds => new(doc.Bounds.X + monitor.X, doc.Bounds.Y + monitor.Y, doc.Bounds.Width, doc.Bounds.Height);
    internal Bitmap Render(bool formula) => doc.Render(formula);

    internal Capture(Bitmap source, Rectangle monitor, Rectangle safe, List<Rectangle> windows)
    {
        this.monitor = monitor;
        safe.Offset(-monitor.Left, -monitor.Top);
        this.safe = Rectangle.Inflate(safe, -7, -7);
        image = source;
        doc = new Document(source);
        regions = new Regions(source, windows);
        Text = "FormulaSnip";
        FormBorderStyle = FormBorderStyle.None;
        AutoScaleMode = AutoScaleMode.None;
        StartPosition = FormStartPosition.Manual;
        ShowInTaskbar = false;
        TopMost = true;
        DoubleBuffered = true;
        Bounds = monitor;
        Cursor = Cursors.Cross;
        Shown += (_, _) =>
        {
            Bounds = monitor;
            Activate();
            HoverAt(PointToClient(Cursor.Position));
        };
        Deactivate += (_, _) => { if (Visible && !Disposing && Result == Output.Cancel) Close(); };
    }

    private void HoverAt(Point p)
    {
        pointer = p;
        var previous = Preview;
        targets = regions.At(p);
        int previousIndex = targets.IndexOf(previous);
        level = level > 0 && previousIndex >= 0 ? previousIndex : 0;
        if (previous != Preview) Invalidate();
    }

    private void Nest(int step)
    {
        if (targets.Count == 0 || !doc.Bounds.IsEmpty) return;
        level = Math.Clamp((fullWindow ? targets.Count - 1 : level) + step, 0, targets.Count - 1);
        fullWindow = false;
        Invalidate();
    }

    private void UpdateBar()
    {
        bar.Layout(doc.Bounds, safe, ScaleFactor);
        Invalidate();
    }

    private void SelectTool(Tool tool)
    {
        EndText(true);
        switch (tool)
        {
            case Tool.Undo: case Tool.Redo: doc.Step(tool == Tool.Redo); break;
            case Tool.Cancel: Close(); return;
            case Tool.Formula: Finish(Output.Formula); return;
            case Tool.Copy: Finish(Output.Copy); return;
            case Tool.Save: Finish(Output.Save); return;
            case Tool.Pin: Finish(Output.Pin); return;
            default:
                if (bar.Active != Tool.None) styles[bar.Active] = (bar.ColorIndex, bar.Thickness);
                bar.Active = bar.Active == tool ? Tool.None : tool;
                (bar.ColorIndex, bar.Thickness) = styles.GetValueOrDefault(bar.Active, (bar.Active == Tool.Highlight ? 1 : 0, 1));
                break;
        }
        UpdateBar();
    }

    private void Finish(Output result)
    {
        EndText(true);
        if (doc.Bounds.IsEmpty && !Preview.IsEmpty) doc.Commit(Preview);
        if (doc.Bounds.IsEmpty) return;
        Result = result;
        Close();
    }

    // Eight handles in clockwise order. Odd indices only resize one axis.
    private static Point[] Grips(Rectangle r)
    {
        int x = r.X + r.Width / 2, y = r.Y + r.Height / 2;
        return [r.Location, new(x,r.Top), new(r.Right,r.Top), new(r.Right,y),
            new(r.Right,r.Bottom), new(x,r.Bottom), new(r.Left,r.Bottom), new(r.Left,y)];
    }

    private int HandleAt(Point p) => doc.Bounds.IsEmpty ? -1 :
        Array.FindIndex(Grips(doc.Bounds), q => Math.Abs(p.X - q.X) <= 6 * ScaleFactor && Math.Abs(p.Y - q.Y) <= 6 * ScaleFactor);

    private static Point Limit(Point p, Rectangle r) =>
        new(Math.Clamp(p.X, r.Left, r.Right), Math.Clamp(p.Y, r.Top, r.Bottom));

    private Rectangle Drag(Point p)
    {
        var r = doc.Bounds;
        p = Limit(p, ClientRectangle);
        if (grip >= 0)
        {
            int l = grip is 0 or 6 or 7 ? Math.Min(p.X, r.Right - 3) : r.Left;
            int t = grip is 0 or 1 or 2 ? Math.Min(p.Y, r.Bottom - 3) : r.Top;
            int right = grip is 2 or 3 or 4 ? Math.Max(p.X, r.Left + 3) : r.Right;
            int bottom = grip is 4 or 5 or 6 ? Math.Max(p.Y, r.Top + 3) : r.Bottom;
            return Rectangle.FromLTRB(l, t, right, bottom);
        }
        if (r.Contains(down))
            return new Rectangle(Math.Clamp(r.X + p.X - down.X, 0, Width - r.Width), Math.Clamp(r.Y + p.Y - down.Y, 0, Height - r.Height), r.Width, r.Height);
        return Mark.Between(down, p);
    }

    protected override void OnMouseWheel(MouseEventArgs e) => Nest(Math.Sign(e.Delta));

    protected override void OnMouseDown(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Right)
        {
            if (editor != null) { EndText(false); return; }
            if (doc.Bounds.IsEmpty) { Close(); return; }
            if (bar.Active != Tool.None) { SelectTool(bar.Active); return; }
            doc.Clear(); HoverAt(e.Location); UpdateBar(); return;
        }
        if (e.Button != MouseButtons.Left) return;
        var hit = bar.Hit(e.Location);
        if (hit.Style != Toolbar.NoStyle)
        {
            if (hit.Style < 6) bar.ColorIndex = hit.Style;
            else
            {
                bar.Solid = hit.Style == 9;
                if (!bar.Solid) bar.Thickness = hit.Style - 6;
            }
            if (editor != null)
            {
                editor.ForeColor = Toolbar.Colors[bar.ColorIndex];
                editor.Font = NewMark(editor.Location).LabelFont();
                editor.Focus();
            }
            Invalidate();
            return;
        }
        if (hit.Tool != Tool.None) { SelectTool(hit.Tool); return; }
        EndText(true);
        down = e.Location;
        grip = HandleAt(down);
        if (doc.Bounds.IsEmpty && !Preview.Contains(down)) HoverAt(down);
        if (doc.Bounds.Contains(down) && grip < 0)
        {
            if (bar.Active == Tool.Text) { BeginText(down); return; }
            if (bar.Active == Tool.Erase)
            {
                remaining = doc.Marks.ToList();
                Erase(down);
            }
            else if (bar.Active != Tool.None) draft = NewMark(down);
            else if (e.Clicks == 2) { Finish(Output.Copy); return; }
        }
        pressed = true;
        base.Capture = true;
        Invalidate();
    }

    private Mark NewMark(Point point) => new(bar.Active, point, Toolbar.Colors[bar.ColorIndex],
        bar.Active == Tool.Mosaic && bar.Solid ? 3 : bar.Thickness, ScaleFactor);

    private void Erase(Point p)
    {
        int i = remaining!.FindLastIndex(m => m.Hits(p));
        if (i >= 0) remaining.RemoveAt(i);
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        pointer = e.Location;
        if (pressed)
        {
            if (remaining != null) Erase(pointer);
            else if (draft != null)
            {
                Point p = Limit(pointer, doc.Bounds);
                if (draft.Tool is Tool.Pen or Tool.Highlight)
                {
                    if (draft.End != p) draft.Points.Add(p);
                }
                else draft.End = p;
            }
            else if (moving || Math.Abs(pointer.X - down.X) + Math.Abs(pointer.Y - down.Y) >= 3)
            {
                moving = true;
                dragBounds = Drag(pointer);
            }
            Invalidate();
        }
        else if (doc.Bounds.IsEmpty) HoverAt(pointer);
        else
        {
            var hit = bar.Hit(pointer);
            Cursor = hit.Tool != Tool.None || hit.Style >= 0 ? Cursors.Hand : HandleAt(pointer) switch
            {
                0 or 4 => Cursors.SizeNWSE,
                2 or 6 => Cursors.SizeNESW,
                1 or 5 => Cursors.SizeNS,
                3 or 7 => Cursors.SizeWE,
                _ => bar.Active == Tool.Text ? Cursors.IBeam :
                    doc.Bounds.Contains(pointer) && bar.Active == Tool.None ? Cursors.SizeAll : Cursors.Cross
            };
            Invalidate(bar.Area);
        }
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        if (e.Button != MouseButtons.Left || !pressed) return;
        if (remaining == null) OnMouseMove(e);
        pressed = false;
        base.Capture = false;
        if (remaining != null)
        {
            if (remaining.Count != doc.Marks.Length) doc.Commit(doc.Bounds, remaining.ToArray());
        }
        else if (draft != null)
        {
            if (draft.Valid && draft.Tool == Tool.Crop) { doc.Commit(draft.Rect); bar.Active = Tool.None; }
            else if (draft.Valid) doc.Commit(doc.Bounds, [.. doc.Marks, draft]);
        }
        else if (moving) doc.Commit(dragBounds);
        else if (doc.Bounds.IsEmpty) doc.Commit(Preview);
        draft = null; remaining = null; moving = false; grip = -1;
        UpdateBar();
    }

    private void BeginText(Point p)
    {
        var crop = doc.Bounds;
        int x = Math.Max(crop.Left, Math.Min(p.X, crop.Right - 100));
        int y = Math.Max(crop.Top, Math.Min(p.Y, crop.Bottom - (int)(35 * ScaleFactor)));
        editor = new TextBox
        {
            Location = new Point(x, y),
            Width = crop.Right - x,
            Height = Math.Min(75, crop.Bottom - y),
            Multiline = true,
            AcceptsReturn = true,
            BorderStyle = BorderStyle.FixedSingle,
            Font = NewMark(p).LabelFont(),
            ForeColor = Toolbar.Colors[bar.ColorIndex],
            BackColor = bar.ColorIndex == 5 ? Color.DimGray : Color.White
        };
        Controls.Add(editor);
        editor.Focus();
    }

    private void EndText(bool commit)
    {
        if (editor == null) return;
        if (commit && !string.IsNullOrWhiteSpace(editor.Text))
        {
            var mark = NewMark(editor.Location);
            mark.Text = editor.Text;
            var size = TextRenderer.MeasureText(mark.Text, editor.Font,
                new Size(editor.Width, int.MaxValue), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
            mark.End = new Point(Math.Min(doc.Bounds.Right, editor.Left + size.Width + 6),
                Math.Min(doc.Bounds.Bottom, editor.Top + size.Height + 5));
            doc.Commit(doc.Bounds, [.. doc.Marks, mark]);
        }
        var font = editor.Font;
        editor.Dispose(); editor = null; font.Dispose();
        Focus(); UpdateBar();
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys key)
    {
        if (editor != null)
        {
            if (key is Keys.Enter or Keys.Escape) { EndText(key == Keys.Enter); return true; }
            if (key == (Keys.Control | Keys.S)) { Finish(Output.Save); return true; }
            return base.ProcessCmdKey(ref msg, key);
        }
        if (key == Keys.Escape) { Close(); return true; }
        if (pressed) return true;
        if (key is Keys.Enter or Keys.C or (Keys.Control | Keys.C)) { Finish(Output.Copy); return true; }
        if (key is Keys.S or (Keys.Control | Keys.S)) { Finish(Output.Save); return true; }
        if (key == Keys.P) { Finish(Output.Pin); return true; }
        if (key == Keys.L) { Finish(Output.Formula); return true; }
        if (doc.Bounds.IsEmpty)
        {
            if (key == Keys.Tab) { fullWindow = !fullWindow; level = 0; Invalidate(); }
            if (key == Keys.Up || key == Keys.Down) Nest(key == Keys.Up ? 1 : -1);
            return true;
        }
        var tool = key switch
        {
            Keys.R => Tool.Crop,
            Keys.B => Tool.Box,
            Keys.O => Tool.Oval,
            Keys.A => Tool.Arrow,
            Keys.D => Tool.Pen,
            Keys.H => Tool.Highlight,
            Keys.M => Tool.Mosaic,
            Keys.T => Tool.Text,
            Keys.E => Tool.Erase,
            Keys.Control | Keys.Z => Tool.Undo,
            Keys.Control | Keys.Y or Keys.Control | Keys.Shift | Keys.Z => Tool.Redo,
            _ => Tool.None
        };
        if (tool != Tool.None) { SelectTool(tool); return true; }
        var k = key & Keys.KeyCode;
        if (k is Keys.Left or Keys.Right or Keys.Up or Keys.Down)
        {
            int x = k == Keys.Left ? -1 : k == Keys.Right ? 1 : 0;
            int y = k == Keys.Up ? -1 : k == Keys.Down ? 1 : 0;
            var rect = doc.Bounds;
            if (key.HasFlag(Keys.Shift)) rect.Size = new Size(rect.Width + x, rect.Height + y);
            else rect.Offset(x, y);
            if (ClientRectangle.Contains(rect)) doc.Commit(rect);
            UpdateBar();
            return true;
        }
        return base.ProcessCmdKey(ref msg, key);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.DrawImage(image, ClientRectangle, new Rectangle(Point.Empty, image.Size), GraphicsUnit.Pixel);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var rect = Selection.IsEmpty ? Preview : Selection;
        bool selected = !Selection.IsEmpty;
        float s = ScaleFactor;
        if (selected)
        {
            var state = g.Save();
            g.SetClip(rect);
            foreach (var mark in remaining ?? doc.Marks.AsEnumerable()) mark.Draw(g, image);
            if (draft?.Tool == Tool.Crop && draft.Valid)
            {
                using var line = new Pen(Toolbar.Blue, 2 * s) { DashStyle = DashStyle.Dash };
                g.DrawRectangle(line, draft.Rect);
            }
            else draft?.Draw(g, image);
            g.Restore(state);
        }
        if (!rect.IsEmpty)
        {
            using var white = new Pen(Color.White, 3 * s);
            using var blue = new Pen(Toolbar.Blue, 1.8f * s);
            using var fill = new SolidBrush(Toolbar.Blue);
            g.DrawRectangle(white, rect);
            g.DrawRectangle(blue, rect);
            if (selected && !moving)
                foreach (var p in Grips(rect))
                {
                    g.FillEllipse(Brushes.White, p.X - 5 * s, p.Y - 5 * s, 10 * s, 10 * s);
                    g.FillEllipse(fill, p.X - 3.5f * s, p.Y - 3.5f * s, 7 * s, 7 * s);
                }
        }
        if (draft is { Tool: Tool.Crop, Valid: true }) rect = draft.Rect;
        string size = rect.IsEmpty ? "Drag to select" : $"{rect.Width} × {rect.Height} px";
        using var font = new Font("Segoe UI", 12.5f * s, FontStyle.Bold, GraphicsUnit.Pixel);
        int w = TextRenderer.MeasureText(size, font).Width + (int)(16 * s), h = (int)(25 * s);
        int x = Math.Clamp(rect.Left, safe.Left, safe.Right - w);
        int y = rect.Top - h - (int)(7 * s);
        if (rect.IsEmpty) y = safe.Top;
        else if (y < safe.Top) y = Math.Max(safe.Top, rect.Top + (int)(9 * s));
        if (!moving && bar.Area.IntersectsWith(new Rectangle(x, y, w, h))) y = Math.Max(safe.Top, bar.Area.Top - h - 6);
        var label = new Rectangle(x, y, w, h);
        using var dark = new SolidBrush(Toolbar.Ink);
        Toolbar.Round(g, dark, label, 6 * s);
        TextRenderer.DrawText(g, size, font, label, Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        if (!moving && selected) bar.Draw(g, pointer, doc);
    }
}
