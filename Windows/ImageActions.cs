using System.Drawing.Imaging;

namespace FormulaSnip;

internal static class ImageActions
{
    internal static void Copy(Bitmap bitmap)
    {
        using var stream = new MemoryStream();
        bitmap.Save(stream, ImageFormat.Png);
        stream.Position = 0;
        var formats = new DataObject();
        formats.SetData("PNG", false, stream);
        formats.SetImage(bitmap);
        Clipboard.SetDataObject(formats, true, 6, 50);
    }

    internal static Bitmap? Read()
    {
        if (Clipboard.TryGetData<MemoryStream>("PNG", out var png) && png != null)
        {
            using (png)
            using (var decoded = Image.FromStream(png))
                return new Bitmap(decoded);
        }
        using var image = Clipboard.GetImage();
        return image == null ? null : new Bitmap(image);
    }

    internal static void Save(Bitmap image)
    {
        using var dialog = new SaveFileDialog
        {
            FileName = $"FormulaSnip {DateTime.Now:yyyy-MM-dd HH.mm.ss}.png",
            Filter = "PNG files|*.png",
            AddExtension = true,
            DefaultExt = "png"
        };
        if (dialog.ShowDialog() == DialogResult.OK) image.Save(dialog.FileName, ImageFormat.Png);
    }
}

internal sealed class Pin : Form
{
    private readonly Bitmap image;
    private readonly ContextMenuStrip menu = new();
    private Point drag;

    internal Pin(Bitmap source, Point? at, Action<Action> guard)
    {
        Text = "Pinned image";
        image = new Bitmap(source);
        TopMost = true;
        ShowInTaskbar = false;
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.Manual;
        AutoScaleMode = AutoScaleMode.None;
        DoubleBuffered = true;
        var screen = Screen.FromPoint(at ?? Cursor.Position).WorkingArea;
        double scale = at != null ? 1 : Math.Min(1, Math.Min(screen.Width * 0.8 / image.Width, screen.Height * 0.8 / image.Height));
        Size = new Size(Math.Max(1, (int)(image.Width * scale)), Math.Max(1, (int)(image.Height * scale)));
        Location = at ?? new Point(screen.X + (screen.Width - Width) / 2, screen.Y + (screen.Height - Height) / 2);
        menu.Items.Add("Copy Image", null, (_, _) => guard(() => ImageActions.Copy(image)));
        menu.Items.Add("Save as PNG…", null, (_, _) => guard(() => ImageActions.Save(image)));
        menu.Items.Add("Close Pin", null, (_, _) => Close());
        ContextMenuStrip = menu;
        MouseDown += (_, e) => drag = e.Location;
        MouseMove += (_, e) =>
        {
            if (e.Button == MouseButtons.Left)
                Location = new Point(Left + e.X - drag.X, Top + e.Y - drag.Y);
        };
        MouseDoubleClick += (_, e) => { if (e.Button == MouseButtons.Left) Close(); };
        KeyDown += (_, e) =>
        {
            if (e.KeyCode == Keys.Escape) Close();
            if (e.Control && e.KeyCode == Keys.C) guard(() => ImageActions.Copy(image));
            if (e.Control && e.KeyCode == Keys.S) guard(() => ImageActions.Save(image));
        };
    }

    protected override void OnPaint(PaintEventArgs e) => e.Graphics.DrawImage(image, ClientRectangle);
    protected override void Dispose(bool disposing)
    {
        if (disposing) { menu.Dispose(); image.Dispose(); }
        base.Dispose(disposing);
    }
}
