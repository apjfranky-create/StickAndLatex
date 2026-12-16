using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace FormulaSnip;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        ApplicationConfiguration.Initialize();
        if (args.Length == 3 && args[0] == "--self-test")
            return Checks.Run(args[1], args[2]);

        using var instance = new Mutex(true, @"Local\FormulaSnip.App", out bool first);
        if (!first) return 0;
        SynchronizationContext.SetSynchronizationContext(new WindowsFormsSynchronizationContext());
        using var tray = new Tray();
        Application.Run(tray);
        return 0;
    }
}

internal sealed class KeysWindow : NativeWindow, IDisposable
{
    [DllImport("user32.dll")] private static extern bool RegisterHotKey(IntPtr hwnd, int id, uint flags, uint key);
    [DllImport("user32.dll")] private static extern bool UnregisterHotKey(IntPtr hwnd, int id);
    [DllImport("user32.dll")] internal static extern uint GetClipboardSequenceNumber();

    private readonly Action<bool> start;
    internal readonly bool Primary, Inline;

    internal KeysWindow(Action<bool> start)
    {
        this.start = start;
        CreateHandle(new CreateParams { Parent = new IntPtr(-3) });
        const uint noRepeat = 0x4000;
        Primary = RegisterHotKey(Handle, 1, noRepeat, (uint)Keys.F1);
        Inline = RegisterHotKey(Handle, 2, noRepeat | 2 | 4, (uint)Keys.M);
    }

    protected override void WndProc(ref Message message)
    {
        if (message.Msg == 0x312) start(message.WParam == 2);
        else base.WndProc(ref message);
    }

    public void Dispose()
    {
        if (Primary) UnregisterHotKey(Handle, 1);
        if (Inline) UnregisterHotKey(Handle, 2);
        DestroyHandle();
    }
}

internal enum Format { Source, Inline, Display }
internal enum Output { Copy, Pin, Save, Formula, Cancel }

internal sealed class Tray : ApplicationContext
{
    private readonly NotifyIcon icon;
    private readonly ContextMenuStrip menu = new();
    private readonly KeysWindow hotkeys;
    private readonly List<Pin> pins = new();
    private Capture? capture;
    private bool working, exiting;
    private string? last;
    private Format format;
    private const string Settings = @"Software\FormulaSnip";
    private const string Startup = @"Software\Microsoft\Windows\CurrentVersion\Run";

    internal Tray()
    {
        using var settings = Registry.CurrentUser.OpenSubKey(Settings);
        Enum.TryParse(settings?.GetValue("Format") as string, out format);
        icon = new NotifyIcon
        {
            Text = "FormulaSnip — F1 to capture",
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath),
            ContextMenuStrip = menu,
            Visible = true
        };
        hotkeys = new KeysWindow(Start);
        icon.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) Start(false); };
        Add("Capture", () => Start(false), hotkeys.Primary ? "F1" : "");
        Add("Capture with Inline Math", () => Start(true), hotkeys.Inline ? "Ctrl+Shift+M" : "");
        Add("Recognize Formula from Clipboard", () => ReadClipboard(false));
        Add("Pin Image from Clipboard", () => ReadClipboard(true));
        var close = Add("Close All Pins", () => { foreach (var p in pins.ToArray()) p.Close(); });
        var recopy = new ToolStripMenuItem("Copy Last Formula As");
        menu.Items.Add(recopy);
        menu.Items.Add(new ToolStripSeparator());
        var formats = new ToolStripMenuItem("LaTeX Format");
        menu.Items.Add(formats);
        foreach (var f in Enum.GetValues<Format>())
        {
            string name = f switch { Format.Inline => "Inline Math", Format.Display => "Display Math", _ => "LaTeX Source" };
            recopy.DropDownItems.Add(name, null, (_, _) => { if (last != null) CopyFormula(last, f); });
            formats.DropDownItems.Add(name, null, (_, _) => Guard(() =>
            {
                using var key = Registry.CurrentUser.CreateSubKey(Settings);
                key.SetValue("Format", f.ToString());
                format = f;
            }));
        }
        var startup = Add("Open at Login", () =>
        {
            using var key = Registry.CurrentUser.CreateSubKey(Startup);
            if (key.GetValue("FormulaSnip") == null)
                key.SetValue("FormulaSnip", "\"" + Application.ExecutablePath + "\"");
            else key.DeleteValue("FormulaSnip");
        });
        menu.Opening += (_, _) =>
        {
            close.Enabled = pins.Count > 0;
            recopy.Enabled = last != null;
            using var key = Registry.CurrentUser.OpenSubKey(Startup);
            startup.Checked = key?.GetValue("FormulaSnip") != null;
            foreach (ToolStripMenuItem item in formats.DropDownItems)
                item.Checked = formats.DropDownItems.IndexOf(item) == (int)format;
        };
        menu.Items.Add(new ToolStripSeparator());
        Add("FormulaSnip Help", () => Process.Start(new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "Help.txt")) { UseShellExecute = true }));
        Add("Quit FormulaSnip", ExitThread);
        if (!hotkeys.Primary || !hotkeys.Inline)
            Notify("A shortcut is already in use. Right-click the tray icon to capture.");
    }

    private ToolStripMenuItem Add(string name, Action action, string shortcut = "")
    {
        var item = new ToolStripMenuItem(name, null, (_, _) => Guard(action)) { ShortcutKeyDisplayString = shortcut };
        menu.Items.Add(item);
        return item;
    }

    private void Notify(string text)
    {
        if (!exiting) icon.ShowBalloonTip(2400, "FormulaSnip", text, ToolTipIcon.Info);
    }

    private void Guard(Action action)
    {
        try { action(); }
        catch (Exception e) { Notify(e is InvalidDataException ? e.Message : "Could not complete the action. Please try again."); }
    }

    private async void Start(bool inline)
    {
        if (capture != null) { capture.Close(); return; }
        if (working || exiting) return;
        working = true;
        try
        {
            if (menu.Visible) menu.Close();
            await Task.Delay(90);
            if (exiting) return;
            var screen = Screen.FromPoint(Cursor.Position);
            var windows = Regions.Windows(screen.Bounds);
            using var image = new Bitmap(screen.Bounds.Width, screen.Bounds.Height, PixelFormat.Format32bppRgb);
            using (var graphics = Graphics.FromImage(image))
                graphics.CopyFromScreen(screen.Bounds.Location, Point.Empty, screen.Bounds.Size);
            using var dialog = new Capture(image, screen.Bounds, screen.WorkingArea, windows);
            capture = dialog;
            dialog.ShowDialog();
            capture = null;
            if (dialog.Result == Output.Cancel || exiting) return;
            using var result = dialog.Render(dialog.Result == Output.Formula);
            switch (dialog.Result)
            {
                case Output.Copy: ImageActions.Copy(result); break;
                case Output.Pin: PinImage(result, dialog.GlobalBounds.Location); break;
                case Output.Save: ImageActions.Save(result); break;
                case Output.Formula: await Recognize(result, inline ? Format.Inline : format); break;
            }
        }
        catch (Exception e) { Notify(e is InvalidDataException ? e.Message : "Capture failed. Try another area."); }
        finally { capture = null; working = false; }
    }

    private async void ReadClipboard(bool pin)
    {
        if (working) return;
        working = true;
        try
        {
            using var source = ImageActions.Read();
            if (source == null) { Notify("Copy an image first."); return; }
            if (pin) PinImage(source, null);
            else await Recognize(source, format);
        }
        catch (Exception e) { Notify(e is InvalidDataException ? e.Message : "Could not read the clipboard image."); }
        finally { working = false; }
    }

    private async Task Recognize(Bitmap image, Format output)
    {
        var change = KeysWindow.GetClipboardSequenceNumber();
        icon.Text = "FormulaSnip — Recognizing formula…";
        try
        {
            last = await Task.Run(() => Formula.Recognize(image));
            if (exiting) return;
            if (change == KeysWindow.GetClipboardSequenceNumber()) CopyFormula(last, output);
            else Notify("Clipboard changed. Choose Copy Last Formula As to retrieve the result.");
        }
        catch (Exception e) { Notify(e is InvalidDataException ? e.Message : "Could not recognize the formula. Check the model folder and select one equation."); }
        finally { if (!exiting) icon.Text = "FormulaSnip — F1 to capture"; }
    }

    private void CopyFormula(string text, Format output)
    {
        Clipboard.SetText(Formula.FormatText(text, output));
        Notify("LaTeX copied. Press Ctrl+V to paste.");
    }

    private void PinImage(Bitmap bitmap, Point? at)
    {
        var pin = new Pin(bitmap, at, Guard);
        pins.Add(pin);
        pin.FormClosed += (_, _) => pins.Remove(pin);
        pin.Show();
    }

    protected override void ExitThreadCore()
    {
        exiting = true;
        capture?.Close();
        foreach (var pin in pins.ToArray()) pin.Close();
        hotkeys.Dispose();
        icon.Visible = false;
        icon.Icon?.Dispose();
        icon.Dispose();
        menu.Dispose();
        base.ExitThreadCore();
    }
}
