using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

/// Os Macs no menu do icone na barra de tarefas (botao direito), como a Conexao de Area de Trabalho Remota faz.
static class Recentes
{
    public const string Comando = "--conectar";
    const string Marca = "CommandRemote.Mac.";

    /// Refaz a lista. Devolve os enderecos que a pessoa mandou tirar dela pelo proprio Windows, que nao podem voltar sozinhos.
    public static List<string> Atualizar(IEnumerable<Maquina> maquinas)
    {
        var tirados = new List<string>();
        try
        {
            var lista = (ICustomDestinationList)new DestinationList();
            var iColecao = typeof(IObjectArray).GUID;
            lista.BeginList(out _, ref iColecao, out var fora);
            fora.GetCount(out var n);
            for (uint i = 0; i < n; i++)
            {
                var iLink = typeof(IShellLinkW).GUID;
                try { fora.GetAt(i, ref iLink, out var o); var t = new char[1024]; ((IShellLinkW)o).GetArguments(t, t.Length); if (Endereco(new string(t).TrimEnd('\0')) is { } e) tirados.Add(e); }
                catch (Exception e) when (e is COMException or InvalidCastException) { }
            }
            var itens = (IObjectCollection)new ObjectCollection();
            uint quantos = 0;
            foreach (var m in maquinas.Where(m => m.Endereco != "" && !m.Endereco.Contains('"') && !m.ForaDosRecentes && !tirados.Contains(m.Endereco, StringComparer.OrdinalIgnoreCase)).Take(10)) { itens.AddObject(Link(m)); quantos++; }
            if (quantos > 0) lista.AppendCategory(T("Recente"), (IObjectArray)itens);
            lista.CommitList();
        }
        // Lista desligada nas Configuracoes do Windows, por exemplo: o app segue sem ela.
        catch (Exception e) when (e is COMException or UnauthorizedAccessException or InvalidCastException or ArgumentException) { Registro.Escrever("recentes: " + e.Message); }
        return tirados;
    }

    static string? Endereco(string argumentos) => argumentos.StartsWith(Comando + " \"") && argumentos.EndsWith('"') ? argumentos[(Comando.Length + 2)..^1] : null;

    static object Link(Maquina m)
    {
        var l = (IShellLinkW)new ShellLink();
        l.SetPath(Environment.ProcessPath!);
        l.SetArguments($"{Comando} \"{m.Endereco}\"");
        l.SetIconLocation(Environment.ProcessPath!, 0);
        var p = (IPropertyStore)l;
        var chave = new Chave { grupo = new("F29F85E0-4FF9-1068-AB91-08002B27B3D9"), id = 2 }; // o titulo
        var valor = new Valor { tipo = 31, texto = Marshal.StringToCoTaskMemUni(m.NaLista()) };
        try { p.SetValue(ref chave, ref valor); p.Commit(); } finally { Marshal.FreeCoTaskMem(valor.texto); }
        return l;
    }

    // ---- Um Mac ja aberto: traz a janela dele, porque uma segunda conexao derrubaria a primeira.

    /// Pelo endereco e pela identidade: o mesmo Mac pode ter dois enderecos, o de casa e o do Tailscale.
    public static void Marcar(Form janela, string endereco) => SetProp(janela.Handle, Marca + endereco.ToLowerInvariant(), 1);

    public static bool TrazerParaFrente(string endereco)
    {
        IntPtr achou = 0;
        EnumWindows((h, _) => { if (GetProp(h, Marca + endereco.ToLowerInvariant()) == 0 || !IsWindowVisible(h)) return true; achou = h; return false; }, 0);
        if (achou == 0) return false;
        if (IsIconic(achou)) ShowWindow(achou, 9);
        SetForegroundWindow(achou);
        return true;
    }

    delegate bool Cada(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(Cada c, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SetProp(IntPtr h, string nome, IntPtr v);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetProp(IntPtr h, string nome);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int como);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);

    [StructLayout(LayoutKind.Sequential, Pack = 4)] struct Chave { public Guid grupo; public uint id; }
    [StructLayout(LayoutKind.Sequential)] struct Valor { public ushort tipo, a, b, c; public IntPtr texto, resto; }

    [ComImport, Guid("77F10CF0-3DB5-4966-B520-B7C54FD35ED6")] class DestinationList;
    [ComImport, Guid("2D3468C1-36A7-43B6-AC24-D3F02FD9607A")] class ObjectCollection;
    [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class ShellLink;

    [ComImport, Guid("6332DEBF-87B5-4670-90C0-5E57B408A49E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ICustomDestinationList
    {
        void SetAppID([MarshalAs(UnmanagedType.LPWStr)] string id);
        void BeginList(out uint cabem, ref Guid tipo, out IObjectArray tirados);
        void AppendCategory([MarshalAs(UnmanagedType.LPWStr)] string nome, IObjectArray itens);
        void AppendKnownCategory(int qual);
        void AddUserTasks(IObjectArray itens);
        void CommitList();
    }
    [ComImport, Guid("92CA9DCD-5622-4BBA-A805-5E9F541BD8C9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IObjectArray
    {
        void GetCount(out uint n);
        void GetAt(uint i, ref Guid tipo, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    }
    [ComImport, Guid("5632B1A4-E38A-400A-928A-D4CD63230295"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IObjectCollection
    {
        void GetCount(out uint n);
        void GetAt(uint i, ref Guid tipo, [MarshalAs(UnmanagedType.IUnknown)] out object o);
        void AddObject([MarshalAs(UnmanagedType.IUnknown)] object o);
    }
    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPropertyStore
    {
        void GetCount(out uint n);
        void GetAt(uint i, out Chave c);
        void GetValue(ref Chave c, out Valor v);
        void SetValue(ref Chave c, ref Valor v);
        void Commit();
    }
    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellLinkW
    {
        void GetPath(IntPtr t, int n, IntPtr dados, uint como);
        void GetIDList(out IntPtr id);
        void SetIDList(IntPtr id);
        void GetDescription(IntPtr t, int n);
        void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string t);
        void GetWorkingDirectory(IntPtr t, int n);
        void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string t);
        void GetArguments([Out, MarshalAs(UnmanagedType.LPArray)] char[] t, int n);
        void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string t);
        void GetHotkey(out ushort t);
        void SetHotkey(ushort t);
        void GetShowCmd(out int c);
        void SetShowCmd(int c);
        void GetIconLocation(IntPtr t, int n, out int i);
        void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string t, int i);
        void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string t, uint r);
        void Resolve(IntPtr h, uint como);
        void SetPath([MarshalAs(UnmanagedType.LPWStr)] string t);
    }
}
