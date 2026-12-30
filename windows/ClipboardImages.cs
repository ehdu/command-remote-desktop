using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

/// Copied pictures: they travel both ways as PNG, by the same path as files.
static class ClipboardImages
{
    static readonly uint png = RegisterClipboardFormat("PNG");

    /// Is a picture copied, and not text? Spreadsheets copy both: then the text wins. May run inside the keyboard hook.
    public static bool Copied() => !IsClipboardFormatAvailable(13) && !IsClipboardFormatAvailable(15) && (IsClipboardFormatAvailable(png) || IsClipboardFormatAvailable(8) || IsClipboardFormatAvailable(2));

    /// Reads what is copied; the caller runs the returned function off the window's thread, because compressing a large screen takes time.
    public static Func<byte[]>? Read()
    {
        // The ready-made PNG, when there is one, keeps the transparency.
        if (Clipboard.TryGetData<MemoryStream>("PNG", out var m) && m.ToArray() is { Length: > 8 } b && b.AsSpan(0, 4).SequenceEqual((ReadOnlySpan<byte>)[0x89, 0x50, 0x4E, 0x47])) return () => b;
        if (Clipboard.GetImage() is not { } i) return null;
        return () => { using (i) { using var s = new MemoryStream(); i.Save(s, ImageFormat.Png); return s.ToArray(); } };
    }

    public static void Place(byte[] payload)
    {
        using var s = new MemoryStream(payload);
        using var readOne = Image.FromStream(s);
        using var i = new Bitmap(readOne.Width, readOne.Height, PixelFormat.Format24bppRgb); // for those that do not understand PNG: no transparency, white background
        using (var g = Graphics.FromImage(i)) { g.Clear(Color.White); g.DrawImage(readOne, 0, 0, readOne.Width, readOne.Height); }
        var d = new DataObject();
        d.SetData("PNG", false, new MemoryStream(payload));
        d.SetData(DataFormats.Bitmap, true, i);
        Clipboard.SetDataObject(d, true, 10, 50);
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterClipboardFormat(string name);
    [DllImport("user32.dll")] static extern bool IsClipboardFormatAvailable(uint format);
}
