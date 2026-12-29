using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

/// Imagens copiadas: vao e voltam em PNG, pelo mesmo caminho dos arquivos.
static class Imagens
{
    static readonly uint png = RegisterClipboardFormat("PNG");

    /// Ha uma imagem copiada, e nao um texto? Planilhas copiam os dois: ai vale o texto. Pode rodar no gancho do teclado.
    public static bool Copiada() => !IsClipboardFormatAvailable(13) && !IsClipboardFormatAvailable(15) && (IsClipboardFormatAvailable(png) || IsClipboardFormatAvailable(8) || IsClipboardFormatAvailable(2));

    /// Le o que esta copiado; quem recebe a funcao a chama fora da janela, porque comprimir uma tela grande demora.
    public static Func<byte[]>? Ler()
    {
        // O PNG pronto, quando existe, mantem a transparencia.
        if (Clipboard.TryGetData<MemoryStream>("PNG", out var m) && m.ToArray() is { Length: > 8 } b && b.AsSpan(0, 4).SequenceEqual((ReadOnlySpan<byte>)[0x89, 0x50, 0x4E, 0x47])) return () => b;
        if (Clipboard.GetImage() is not { } i) return null;
        return () => { using (i) { using var s = new MemoryStream(); i.Save(s, ImageFormat.Png); return s.ToArray(); } };
    }

    public static void Colocar(byte[] dados)
    {
        using var s = new MemoryStream(dados);
        using var lida = Image.FromStream(s);
        using var i = new Bitmap(lida.Width, lida.Height, PixelFormat.Format24bppRgb); // para quem nao entende PNG: sem transparencia, com fundo branco
        using (var g = Graphics.FromImage(i)) { g.Clear(Color.White); g.DrawImage(lida, 0, 0, lida.Width, lida.Height); }
        var d = new DataObject();
        d.SetData("PNG", false, new MemoryStream(dados));
        d.SetData(DataFormats.Bitmap, true, i);
        Clipboard.SetDataObject(d, true, 10, 50);
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterClipboardFormat(string nome);
    [DllImport("user32.dll")] static extern bool IsClipboardFormatAvailable(uint formato);
}
