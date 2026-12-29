using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

/// Captura o teclado inteiro (inclusive Win e Alt+Tab) enquanto a tela do Mac esta em foco.
/// Nas teclas de escrever manda a LETRA que o layout do Windows produz, para sair igual mesmo que o Mac use outro layout.
/// Nas demais (setas, F1, modificadores) manda a posicao.
sealed class Teclado : IDisposable
{
    const ushort CMD = 55, CMD_D = 54, OPT = 58, OPT_D = 61, CTRL = 59, CTRL_D = 62, TAB = 48;

    static readonly Dictionary<int, ushort> mapa = new()
    {
        [0x01] = 53, [0x02] = 18, [0x03] = 19, [0x04] = 20, [0x05] = 21, [0x06] = 23, [0x07] = 22, [0x08] = 26, [0x09] = 28, [0x0A] = 25,
        [0x0B] = 29, [0x0C] = 27, [0x0D] = 24, [0x0E] = 51, [0x0F] = TAB,
        [0x10] = 12, [0x11] = 13, [0x12] = 14, [0x13] = 15, [0x14] = 17, [0x15] = 16, [0x16] = 32, [0x17] = 34, [0x18] = 31, [0x19] = 35,
        [0x1A] = 33, [0x1B] = 30, [0x1C] = 36, [0x1D] = CMD,
        [0x1E] = 0, [0x1F] = 1, [0x20] = 2, [0x21] = 3, [0x22] = 5, [0x23] = 4, [0x24] = 38, [0x25] = 40, [0x26] = 37, [0x27] = 41, [0x28] = 39,
        [0x29] = 50, [0x2A] = 56, [0x2B] = 42, [0x2C] = 6, [0x2D] = 7, [0x2E] = 8, [0x2F] = 9, [0x30] = 11, [0x31] = 45, [0x32] = 46,
        [0x33] = 43, [0x34] = 47, [0x35] = 44, [0x36] = 60, [0x37] = 67, [0x38] = OPT, [0x39] = 49, [0x3A] = 57,
        [0x3B] = 122, [0x3C] = 120, [0x3D] = 99, [0x3E] = 118, [0x3F] = 96, [0x40] = 97, [0x41] = 98, [0x42] = 100, [0x43] = 101, [0x44] = 109,
        [0x47] = 89, [0x48] = 91, [0x49] = 92, [0x4A] = 78, [0x4B] = 86, [0x4C] = 87, [0x4D] = 88, [0x4E] = 69,
        [0x4F] = 83, [0x50] = 84, [0x51] = 85, [0x52] = 82, [0x53] = 65, [0x56] = 10, [0x57] = 103, [0x58] = 111,
        [0x73] = 94, [0x7E] = 95, // "/" e "." do ABNT2
        [0x11C] = 76, [0x11D] = CTRL_D, [0x135] = 75, [0x138] = OPT_D, [0x147] = 115, [0x148] = 126, [0x149] = 116, [0x14B] = 123, [0x14D] = 124,
        [0x14F] = 119, [0x150] = 125, [0x151] = 121, [0x152] = 114, [0x153] = 117, [0x15B] = CMD, [0x15C] = CMD_D, [0x15D] = 110,
    };

    readonly Action<ushort, bool> enviar;
    readonly Action<ushort, string> escrever;
    readonly Dictionary<int, ushort> apertadas = new(); // tecla fisica -> codigo que foi mandado
    readonly Proc proc;
    readonly IntPtr gancho;
    bool ativo;

    /// Atalhos que ficam no Windows (Ctrl+Alt+Enter: tela cheia).
    public Action? AoAlternarTela;
    /// Tecla Windows, Alt+Tab, Alt+Esc e Ctrl+Esc valem no Windows, e nao no Mac.
    public bool AtalhosNoWindows;
    /// Aperta ou solta uma tecla no proprio Windows.
    public Action<byte, byte, uint> NoWindows = (vk, scan, op) => keybd_event(vk, scan, op, MEU);
    static readonly IntPtr MEU = 0x4D52;
    /// Tecla que segura o atalho do Windows (Win, Alt ou Ctrl). Ate ela subir, o teclado e todo do Windows.
    int dona;

    /// Chamado no Ctrl+V. Se devolver true, a tecla e segurada ate os arquivos chegarem ao Mac.
    public Func<bool>? AntesDeColar;

    public Teclado(Action<ushort, bool> enviar, Action<ushort, string> escrever)
    {
        this.enviar = enviar;
        this.escrever = escrever;
        proc = Tratar;
        gancho = SetWindowsHookEx(13, proc, GetModuleHandle(null), 0);
    }

    public bool Ativo
    {
        get => ativo;
        set { if (ativo == value) return; ativo = value; dona = 0; if (!value) SoltarTudo(); }
    }

    void SoltarTudo()
    {
        foreach (var c in apertadas.Values) enviar(c, false);
        apertadas.Clear();
    }

    IntPtr Tratar(int n, IntPtr w, IntPtr l)
    {
        if (n < 0 || !ativo) return CallNextHookEx(gancho, n, w, l);
        var k = Marshal.PtrToStructure<KBD>(l);
        bool desceu = (int)w is 0x100 or 0x104;
        if (k.extra == MEU) return CallNextHookEx(gancho, n, w, l);
        if (k.scan == 0x21D) return 1; // Ctrl falso que o Windows gera junto com o AltGr
        int tecla = (int)(k.scan & 0xFF) | ((k.flags & 1) != 0 ? 0x100 : 0);
        // Programas de teclado (Logitech e outros) mandam teclas sem o codigo fisico: descobre pela tecla virtual.
        if (k.scan == 0) { k.scan = MapVirtualKey(k.vk, 0); tecla = (int)(k.scan & 0xFF) | (tecla & 0x100); }
        // O Shift vale pela tecla virtual, venha com o codigo que vier (o direito vem marcado como estendido).
        if (k.vk is 0x10 or 0xA0 or 0xA1)
        {
            int certo = k.vk == 0xA1 || (tecla & 0xFF) == 0x36 ? 0x36 : 0x2A;
            if (desceu && !apertadas.ContainsKey(certo) && vistos.Add((k.vk, tecla, k.flags))) Registro.Escrever($"shift: vk={k.vk:X} codigo={tecla:X} marcas={k.flags:X}");
            tecla = certo; k.scan = (uint)certo;
        }
        if (k.scan == 0 || !mapa.TryGetValue(tecla, out var mac)) return CallNextHookEx(gancho, n, w, l);

        if (dona != 0)
        {
            if (tecla == dona && !desceu) dona = 0;
            return CallNextHookEx(gancho, n, w, l);
        }
        if (AtalhosNoWindows && desceu)
        {
            if (tecla is 0x15B or 0x15C) { dona = tecla; PassarModificadores(); return CallNextHookEx(gancho, n, w, l); }
            int segura = tecla is 0x0F or 0x01 && apertadas.ContainsKey(0x38) ? 0x38
                : tecla == 0x01 && apertadas.ContainsKey(0x1D) ? 0x1D : tecla == 0x01 && apertadas.ContainsKey(0x11D) ? 0x11D : 0;
            if (segura != 0)
            {
                // O Windows ainda nao sabe do Alt, que foi para o Mac: refaz o atalho la na ordem certa.
                dona = segura;
                PassarModificadores();
                NoWindows((byte)k.vk, (byte)k.scan, 0);
                return 1;
            }
        }

        // Windows e Ctrl esquerdo sao Command; o Ctrl direito e o Control. Windows + Ctrl juntos dao Command + Control (Win+Ctrl+Q bloqueia o Mac).
        bool win = apertadas.ContainsKey(0x15B) || apertadas.ContainsKey(0x15C);
        if (desceu && tecla == 0x1D && win) mac = CTRL;
        if (desceu && (tecla is 0x15B or 0x15C) && apertadas.ContainsKey(0x1D)) Trocar(0x1D, CTRL);
        bool ctrl = apertadas.ContainsKey(0x1D) || apertadas.ContainsKey(0x11D);
        bool comando = apertadas.ContainsValue(CMD) || apertadas.ContainsValue(CMD_D);
        bool alt = apertadas.ContainsKey(0x38);
        if (desceu && tecla == 0x1C && ctrl && alt) { SoltarTudo(); AoAlternarTela?.Invoke(); return 1; }

        if (desceu && mac == 9 && comando && !alt && !apertadas.ContainsKey(tecla) && AntesDeColar?.Invoke() == true) { SoltarTudo(); return 1; }

        // Alt+Tab troca de app no Mac (Cmd+Tab). Ctrl+Tab troca de aba (Control+Tab).
        if (desceu && mac == TAB)
        {
            if (alt) Trocar(0x38, CMD);
            else { if (apertadas.ContainsKey(0x1D)) Trocar(0x1D, CTRL); if (apertadas.ContainsKey(0x11D)) Trocar(0x11D, CTRL_D); }
        }

        if (desceu) { if (!apertadas.TryAdd(tecla, mac)) mac = apertadas[tecla]; }
        else if (apertadas.Remove(tecla, out var antes)) mac = antes;
        else return CallNextHookEx(gancho, n, w, l); // foi apertada antes de a tela ganhar foco
        if (desceu && Escreve(tecla) && Letra(k.vk, k.scan) is { } letra)
        {
            if (letra != "") { acento = ""; escrever(mac, letra); }
            else { acento = saida[0].ToString(); teclaDoAcento = mac; }
            return 1;
        }
        // Enter, Tab ou seta depois de um acento sozinho (' ~ ^): o Windows escreve o acento, e aqui tem de sair tambem.
        if (desceu && acento != "" && !Modificador(tecla))
        {
            ToUnicodeEx(0x20, 0x39, new byte[256], saida, saida.Length, 0, GetKeyboardLayout(0)); // esvazia o acento guardado no Windows
            if (tecla is not (0x0E or 0x01)) { escrever(teclaDoAcento, acento); enviar(teclaDoAcento, false); }
            acento = "";
            if (tecla == 0x0E) { apertadas.Remove(tecla); return 1; } // Backspace so desfaz o acento
        }
        enviar(mac, desceu);
        return 1;
    }

    void PassarModificadores()
    {
        foreach (var (t, vk) in new[] { (0x1D, 0xA2), (0x11D, 0xA3), (0x38, 0xA4), (0x2A, 0xA0), (0x36, 0xA1) })
            if (apertadas.Remove(t, out var c)) { enviar(c, false); NoWindows((byte)vk, (byte)t, t > 0xFF ? 1u : 0); }
    }

    static bool Escreve(int t) => t is >= 0x02 and <= 0x0D or >= 0x10 and <= 0x1B or >= 0x1E and <= 0x29 or >= 0x2B and <= 0x35 or 0x39 or 0x56 or 0x73;

    static bool Modificador(int t) => t is 0x1D or 0x11D or 0x2A or 0x36 or 0x38 or 0x138 or 0x3A or 0x15B or 0x15C;

    readonly HashSet<(uint, int, uint)> vistos = new();
    string acento = ""; // acento que espera a proxima letra
    ushort teclaDoAcento;
    readonly byte[] estado = new byte[256];
    readonly char[] saida = new char[8];

    /// null = nao ha letra (vai a posicao); vazio = acento esperando a proxima tecla.
    string? Letra(uint vk, uint scan)
    {
        if (apertadas.ContainsKey(0x38)) return null; // Alt esquerdo e o Option do Mac
        bool atalho = apertadas.ContainsKey(0x1D) || apertadas.ContainsKey(0x11D) || apertadas.ContainsKey(0x15B) || apertadas.ContainsKey(0x15C);
        bool altgr = apertadas.ContainsKey(0x138);
        // O Caps Lock fica por conta do Mac, que tem o proprio estado.
        estado[0x10] = (byte)(apertadas.ContainsKey(0x2A) || apertadas.ContainsKey(0x36) ? 0x80 : 0);
        estado[0x11] = estado[0x12] = (byte)(altgr ? 0x80 : 0);
        // No atalho, 4 = nao mexer no acento pendente.
        int n = ToUnicodeEx(vk, scan, estado, saida, saida.Length, atalho ? 4u : 0u, GetKeyboardLayout(0));
        if (n < 0) return atalho ? null : "";
        if (n == 0 || n > 4 || saida.AsSpan(0, n).ContainsAnyInRange('\0', '\x1F')) return null;
        return new string(saida, 0, n);
    }

    void Trocar(int tecla, ushort para)
    {
        var atual = apertadas[tecla];
        if (atual == para) return;
        enviar(atual, false);
        apertadas[tecla] = para;
        enviar(para, true);
    }

    public void Dispose() { Ativo = false; UnhookWindowsHookEx(gancho); }

    delegate IntPtr Proc(int n, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] struct KBD { public uint vk, scan, flags, time; public IntPtr extra; }
    [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetWindowsHookEx(int id, Proc p, IntPtr m, uint t);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ToUnicodeEx(uint vk, uint scan, byte[] estado, [Out] char[] saida, int tamanho, uint opcoes, IntPtr layout);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint codigo, uint tipo);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint op, IntPtr extra);
    [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int n, IntPtr w, IntPtr l);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string? n);
}
