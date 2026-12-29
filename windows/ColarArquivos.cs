using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using IData = System.Runtime.InteropServices.ComTypes.IDataObject;

namespace CommandRemoteDesktop;

/// Os arquivos de uma copia do Mac, lidos em ordem e so quando alguem cola. Nada passa pelo disco antes disso.
/// O Mac manda tudo em sequencia; cada pedaco so e confirmado depois de lido, entao quem dita o ritmo e quem cola.
sealed class FluxoMac(ListaArq lista, Action<uint> pedir, Action<uint> confirmar, Action limpar)
{
    public readonly ListaArq Lista = lista;
    readonly object trava = new();
    readonly Queue<byte[]> chegaram = new();
    byte[]? atual; int usado;
    int item; long lido;          // onde a leitura esta
    bool pedido, limpando, quebrado;
    long mexeu;

    /// Uma copia parada ha tempo foi abandonada no meio e nao segura as outras.
    public bool Andando { get { lock (trava) return pedido && !quebrado && item < Lista.itens.Count && Environment.TickCount64 - mexeu < 5000; } }

    /// Chamado pela rede. Diz se o pedaco era daqui.
    public bool Chegou(byte[] d)
    {
        lock (trava)
        {
            if (!pedido || limpando || quebrado) return pedido;
            chegaram.Enqueue(d); Monitor.PulseAll(trava);
            return true;
        }
    }
    /// O Mac recusou o pedido falso que marca o fim do que ainda vinha do pedido anterior: agora sim, pede de novo.
    public bool Limpou()
    {
        lock (trava) { if (!limpando) return false; limpando = false; }
        pedir(Lista.id);
        return true;
    }
    public void Quebrar() { lock (trava) { quebrado = true; chegaram.Clear(); atual = null; Monitor.PulseAll(trava); } }
    /// Quem colava terminou ou cancelou.
    public void Largar()
    {
        lock (trava) { if (!pedido || quebrado || item >= Lista.itens.Count) return; Zerar(); pedido = false; sujo = true; }
        limpar();
    }
    bool sujo; // ja houve um pedido: o proximo precisa esperar o que ainda esta a caminho
    void Zerar() { chegaram.Clear(); atual = null; usado = 0; item = 0; lido = 0; }

    void Pular() { while (item < Lista.itens.Count && (Lista.itens[item].pasta || lido >= Lista.itens[item].tam)) { item++; lido = 0; } }

    /// Le do arquivo `qual`, a partir de `onde`.
    public int Ler(int qual, long onde, byte[] destino, int quantos)
    {
        long resta = Lista.itens[qual].tam - onde;
        if (resta <= 0 || quantos <= 0) return 0;
        lock (trava)
        {
            if (quebrado) throw new IOException();
            mexeu = Environment.TickCount64;
            bool voltar = pedido && (item > qual || item == qual && lido > onde);
            if (onde > 0 && (voltar || !pedido)) throw new IOException(); // so se volta ao comeco de um arquivo
            if (voltar) { Zerar(); pedido = false; sujo = true; }
            if (!pedido)
            {
                pedido = true; Pular();
                if (sujo) { limpando = true; limpar(); pedir(0); } else pedir(Lista.id);
            }
            // Arquivo que a pessoa mandou ignorar: passa por cima dele.
            while (item < qual) Consumir(null, 0, (int)Math.Min(int.MaxValue, Lista.itens[item].tam - lido));
            int n = 0;
            while (n < quantos && n < resta)
            {
                if (n > 0 && atual == null && chegaram.Count == 0) break; // entrega o que ja tem
                n += Consumir(destino, n, (int)Math.Min(quantos - n, resta - n));
            }
            return n;
        }
    }

    int Consumir(byte[]? destino, int em, int max)
    {
        if (atual == null)
        {
            long ate = Environment.TickCount64 + 60_000; // o macOS pode estar perguntando se o app pode ler a pasta
            while (chegaram.Count == 0)
            {
                if (quebrado || Environment.TickCount64 > ate) { quebrado = true; throw new IOException(); }
                Monitor.Wait(trava, 500);
            }
            atual = chegaram.Dequeue(); usado = 4;
        }
        int n = Math.Min(max, atual.Length - usado);
        if (destino != null) Buffer.BlockCopy(atual, usado, destino, em, n);
        usado += n; lido += n; mexeu = Environment.TickCount64;
        if (usado == atual.Length) { atual = null; confirmar(Lista.id); }
        if (lido >= Lista.itens[item].tam) Pular();
        return n;
    }
}

/// O que fica na area de transferencia no lugar dos arquivos. O Explorador pede a lista, mostra a janela de copia dele e le cada arquivo.
sealed class CopiaDoMac : IData, CopiaDoMac.IAssincrona
{
    readonly FluxoMac fluxo;
    readonly Func<FluxoMac, bool> comecar;
    readonly byte[] descricao;
    bool operando;

    static readonly short fDescricao = (short)DataFormats.GetFormat("FileGroupDescriptorW").Id, fConteudo = (short)DataFormats.GetFormat("FileContents").Id, fEfeito = (short)DataFormats.GetFormat("Preferred DropEffect").Id;

    /// `comecar` diz se este fluxo pode usar a conexao agora.
    public CopiaDoMac(FluxoMac fluxo, Func<FluxoMac, bool> comecar)
    {
        this.fluxo = fluxo; this.comecar = comecar;
        var m = new MemoryStream(); var w = new BinaryWriter(m);
        w.Write(fluxo.Lista.itens.Count);
        foreach (var i in fluxo.Lista.itens)
        {
            var nome = string.Join('\\', Arquivos.Limpo(i.nome));
            if (nome.Length > 259) throw new IOException(T("O caminho de um dos arquivos é comprido demais para o Windows."));
            w.Write(0x80004044u);                    // Unicode, janela de andamento, tamanho e atributos
            w.Write(new byte[32]);                   // clsid, icone e posicao
            w.Write(i.pasta ? 0x10u : 0x80u);
            w.Write(new byte[24]);                   // datas
            w.Write((uint)(i.tam >> 32)); w.Write((uint)i.tam);
            var t = new byte[520]; System.Text.Encoding.Unicode.GetBytes(nome, t); w.Write(t);
        }
        descricao = m.ToArray();
    }

    const int FormatoErrado = unchecked((int)0x80040064);

    static FORMATETC Fmt(short id, TYMED t) => new() { cfFormat = id, dwAspect = DVASPECT.DVASPECT_CONTENT, lindex = -1, tymed = t };
    static readonly FORMATETC[] formatos = [Fmt(fDescricao, TYMED.TYMED_HGLOBAL), Fmt(fConteudo, TYMED.TYMED_ISTREAM), Fmt(fEfeito, TYMED.TYMED_HGLOBAL)];

    public int QueryGetData(ref FORMATETC f) { foreach (var x in formatos) if (x.cfFormat == f.cfFormat && (x.tymed & f.tymed) != 0) return 0; return FormatoErrado; }

    public void GetData(ref FORMATETC f, out STGMEDIUM m)
    {
        m = default;
        if (QueryGetData(ref f) != 0) throw new COMException(null, FormatoErrado);
        if (f.cfFormat == fConteudo)
        {
            if (f.lindex < 0 || f.lindex >= fluxo.Lista.itens.Count) throw new COMException(null, unchecked((int)0x80040068));
            m.tymed = TYMED.TYMED_ISTREAM;
            m.unionmember = Marshal.GetComInterfaceForObject<Leitura, IStream>(new Leitura(fluxo, comecar, f.lindex));
            return;
        }
        var d = f.cfFormat == fDescricao ? descricao : [1, 0, 0, 0];
        m.tymed = TYMED.TYMED_HGLOBAL;
        m.unionmember = Marshal.AllocHGlobal(d.Length);
        Marshal.Copy(d, 0, m.unionmember, d.Length);
    }

    public IEnumFORMATETC EnumFormatEtc(DATADIR d)
    {
        if (d != DATADIR.DATADIR_GET) throw new NotImplementedException();
        Marshal.ThrowExceptionForHR(SHCreateStdEnumFmtEtc((uint)formatos.Length, formatos, out var e));
        return e;
    }
    public void GetDataHere(ref FORMATETC f, ref STGMEDIUM m) => throw new COMException(null, FormatoErrado);
    public int GetCanonicalFormatEtc(ref FORMATETC a, out FORMATETC b) { b = a; b.ptd = 0; return 0x00040130; }
    public void SetData(ref FORMATETC f, ref STGMEDIUM m, bool solta) => throw new NotImplementedException(); // o Explorador conta como terminou; nao interessa
    public int DAdvise(ref FORMATETC f, ADVF a, IAdviseSink s, out int c) { c = 0; return unchecked((int)0x80040003); }
    public void DUnadvise(int c) => throw new COMException(null, unchecked((int)0x80040003));
    public int EnumDAdvise(out IEnumSTATDATA? e) { e = null; return unchecked((int)0x80040003); }

    // Com isto a janela de onde se cola nao trava enquanto os arquivos vem.
    public void SetAsyncMode(bool sim) { }
    public void GetAsyncMode(out bool sim) => sim = true;
    public void StartOperation(IBindCtx? c) => operando = true;
    public void InOperation(out bool sim) => sim = operando;
    public void EndOperation(int r, IBindCtx? c, uint efeito) { operando = false; fluxo.Largar(); }

    [ComImport, Guid("3D8B0590-F691-11d2-8EA9-006097DF5BD4"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAssincrona
    {
        void SetAsyncMode([MarshalAs(UnmanagedType.Bool)] bool sim);
        void GetAsyncMode([MarshalAs(UnmanagedType.Bool)] out bool sim);
        void StartOperation(IBindCtx? c);
        void InOperation([MarshalAs(UnmanagedType.Bool)] out bool sim);
        void EndOperation(int r, IBindCtx? c, uint efeito);
    }

    [DllImport("shell32.dll")] static extern int SHCreateStdEnumFmtEtc(uint n, [MarshalAs(UnmanagedType.LPArray)] FORMATETC[] f, out IEnumFORMATETC e);

    sealed class Leitura(FluxoMac fluxo, Func<FluxoMac, bool> comecar, int qual) : IStream
    {
        long onde;
        public void Read(byte[] b, int n, nint lidos)
        {
            int r;
            try { if (!comecar(fluxo)) throw new IOException(); r = fluxo.Ler(qual, onde, b, n); }
            catch (IOException) { throw new COMException(null, unchecked((int)0x8003001E)); } // falha de leitura
            onde += r;
            if (lidos != 0) Marshal.WriteInt32(lidos, r);
        }
        public void Seek(long d, int origem, nint nova)
        {
            long p = origem switch { 0 => d, 1 => onde + d, _ => fluxo.Lista.itens[qual].tam + d };
            if (p != onde && p != 0) throw new COMException(null, unchecked((int)0x80030001));
            onde = p;
            if (nova != 0) Marshal.WriteInt64(nova, p);
        }
        public void Stat(out STATSTG s, int f) => s = new STATSTG { type = 2, cbSize = fluxo.Lista.itens[qual].tam };
        public void CopyTo(IStream para, long n, nint lidos, nint escritos)
        {
            var b = new byte[131072]; long foi = 0;
            while (foi < n) { int r = fluxo.Ler(qual, onde, b, (int)Math.Min(b.Length, n - foi)); if (r == 0) break; para.Write(b, r, 0); onde += r; foi += r; }
            if (lidos != 0) Marshal.WriteInt64(lidos, foi);
            if (escritos != 0) Marshal.WriteInt64(escritos, foi);
        }
        public void Write(byte[] b, int n, nint e) => throw new COMException(null, unchecked((int)0x80030005));
        public void SetSize(long n) => throw new COMException(null, unchecked((int)0x80030005));
        public void Clone(out IStream s) => throw new NotImplementedException();
        public void Commit(int f) { }
        public void Revert() { }
        public void LockRegion(long a, long b, int c) => throw new COMException(null, unchecked((int)0x80030001));
        public void UnlockRegion(long a, long b, int c) => throw new COMException(null, unchecked((int)0x80030001));
    }

    // ---- A area de transferencia. Quem a ocupa atende quem cola, e isso espera a rede: tem linha propria, para a janela nunca parar.

    static readonly Lazy<Control> linha = new(() =>
    {
        Control? c = null; using var pronta = new ManualResetEventSlim();
        var t = new Thread(() => { Application.OleRequired(); c = new Control(); c.CreateControl(); _ = c.Handle; pronta.Set(); Application.Run(); }) { IsBackground = true, Name = "copia" };
        t.SetApartmentState(ApartmentState.STA); t.Start(); pronta.Wait();
        return c!;
    });
    static CopiaDoMac? posta;

    /// Devolve o numero da copia, ou 0 se outro programa estava usando a area de transferencia.
    public static uint Colocar(CopiaDoMac c) => linha.Value.Invoke(() =>
    {
        for (int i = 0; i < 10; i++) { if (OleSetClipboard(c) == 0) { posta = c; return GetClipboardSequenceNumber(); } Thread.Sleep(20); }
        return 0u;
    });
    /// A conexao acabou: os arquivos nao podem mais vir. Nao mexe se ja copiaram outra coisa.
    public static void Tirar()
    {
        if (linha.IsValueCreated) linha.Value.BeginInvoke(() => { if (posta != null && OleIsCurrentClipboard(posta) == 0) OleSetClipboard(null); posta = null; });
    }

    [DllImport("ole32.dll")] static extern int OleSetClipboard(IData? d);
    [DllImport("ole32.dll")] static extern int OleIsCurrentClipboard(IData d);
    [DllImport("user32.dll")] static extern uint GetClipboardSequenceNumber();
}
