using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

/// Captures the whole keyboard (Win and Alt+Tab included) while the Mac's screen has the focus.
/// For typing keys it sends the LETTER the Windows layout produces, so it comes out the same even if the Mac uses another layout.
/// For the others (arrows, F1, modifiers) it sends the position.
sealed class KeyboardHook : IDisposable
{
    const ushort CMD = 55, CMD_D = 54, OPT = 58, OPT_D = 61, CTRL = 59, CTRL_D = 62, TAB = 48;

    static readonly Dictionary<int, ushort> keyMap = new()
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
        [0x73] = 94, [0x7E] = 95, // "/" and "." on ABNT2
        [0x11C] = 76, [0x11D] = CTRL_D, [0x135] = 75, [0x138] = OPT_D, [0x147] = 115, [0x148] = 126, [0x149] = 116, [0x14B] = 123, [0x14D] = 124,
        [0x14F] = 119, [0x150] = 125, [0x151] = 121, [0x152] = 114, [0x153] = 117, [0x15B] = CMD, [0x15C] = CMD_D, [0x15D] = 110,
    };

    readonly Action<ushort, bool> send;
    readonly Action<ushort, string> write;
    readonly Dictionary<int, ushort> pressedKeys = new(); // physical key -> code that was sent
    readonly Proc proc;
    readonly IntPtr hook;
    bool active;

    /// Shortcuts that stay on Windows (Ctrl+Alt+Enter: full screen).
    public Action? OnToggleScreen;
    /// The Windows key, Alt+Tab, Alt+Esc and Ctrl+Esc act on Windows, and not on the Mac.
    public bool ShortcutsOnWindows;
    /// Presses or releases a key on Windows itself.
    public Action<byte, byte, uint> OnWindows = (vk, scan, op) => keybd_event(vk, scan, op, MINE);
    static readonly IntPtr MINE = 0x4D52;
    /// The key that holds the Windows shortcut (Win, Alt or Ctrl). Until it goes up, the keyboard belongs to Windows.
    int ownerForm;

    /// Called on Ctrl+V. If it returns true, the key is held until the files reach the Mac.
    public Func<bool>? BeforePaste;

    public KeyboardHook(Action<ushort, bool> send, Action<ushort, string> write)
    {
        this.send = send;
        this.write = write;
        proc = HandleMessage;
        hook = SetWindowsHookEx(13, proc, GetModuleHandle(null), 0);
    }

    public bool Active
    {
        get => active;
        set { if (active == value) return; active = value; ownerForm = 0; if (!value) ReleaseAll(); }
    }

    void ReleaseAll()
    {
        foreach (var c in pressedKeys.Values) send(c, false);
        pressedKeys.Clear();
    }

    IntPtr HandleMessage(int n, IntPtr w, IntPtr l)
    {
        if (n < 0 || !active) return CallNextHookEx(hook, n, w, l);
        var k = Marshal.PtrToStructure<KBD>(l);
        bool wentDown = (int)w is 0x100 or 0x104;
        if (k.extra == MINE) return CallNextHookEx(hook, n, w, l);
        if (k.scan == 0x21D) return 1; // Fake Ctrl that Windows generates along with AltGr
        int key = (int)(k.scan & 0xFF) | ((k.flags & 1) != 0 ? 0x100 : 0);
        // Keyboard software (Logitech and others) sends keys without the physical code: find it from the virtual key.
        if (k.scan == 0) { k.scan = MapVirtualKey(k.vk, 0); key = (int)(k.scan & 0xFF) | (key & 0x100); }
        // Shift counts by its virtual key, whatever code it comes with (the right one comes marked as extended).
        if (k.vk is 0x10 or 0xA0 or 0xA1)
        {
            int right = k.vk == 0xA1 || (key & 0xFF) == 0x36 ? 0x36 : 0x2A;
            if (wentDown && !pressedKeys.ContainsKey(right) && seenIds.Add((k.vk, key, k.flags))) Log.Write($"shift: vk={k.vk:X} code={key:X} flags={k.flags:X}");
            key = right; k.scan = (uint)right;
        }
        if (k.scan == 0 || !keyMap.TryGetValue(key, out var mac)) return CallNextHookEx(hook, n, w, l);

        if (ownerForm != 0)
        {
            if (key == ownerForm && !wentDown) ownerForm = 0;
            return CallNextHookEx(hook, n, w, l);
        }
        if (ShortcutsOnWindows && wentDown)
        {
            if (key is 0x15B or 0x15C) { ownerForm = key; PassModifiers(); return CallNextHookEx(hook, n, w, l); }
            int holds = key is 0x0F or 0x01 && pressedKeys.ContainsKey(0x38) ? 0x38
                : key == 0x01 && pressedKeys.ContainsKey(0x1D) ? 0x1D : key == 0x01 && pressedKeys.ContainsKey(0x11D) ? 0x11D : 0;
            if (holds != 0)
            {
                // Windows does not know about the Alt yet, since it went to the Mac: redo the shortcut there in the right order.
                ownerForm = holds;
                PassModifiers();
                OnWindows((byte)k.vk, (byte)k.scan, 0);
                return 1;
            }
        }

        // Windows and left Ctrl are Command; right Ctrl is Control. Windows + Ctrl together make Command + Control (Win+Ctrl+Q locks the Mac).
        bool win = pressedKeys.ContainsKey(0x15B) || pressedKeys.ContainsKey(0x15C);
        if (wentDown && key == 0x1D && win) mac = CTRL;
        if (wentDown && (key is 0x15B or 0x15C) && pressedKeys.ContainsKey(0x1D)) SwapTo(0x1D, CTRL);
        bool ctrl = pressedKeys.ContainsKey(0x1D) || pressedKeys.ContainsKey(0x11D);
        bool command = pressedKeys.ContainsValue(CMD) || pressedKeys.ContainsValue(CMD_D);
        bool alt = pressedKeys.ContainsKey(0x38);
        if (wentDown && key == 0x1C && ctrl && alt) { ReleaseAll(); OnToggleScreen?.Invoke(); return 1; }

        if (wentDown && mac == 9 && command && !alt && !pressedKeys.ContainsKey(key) && BeforePaste?.Invoke() == true) { ReleaseAll(); return 1; }

        // Alt+Tab switches apps on the Mac (Cmd+Tab). Ctrl+Tab switches tabs (Control+Tab).
        if (wentDown && mac == TAB)
        {
            if (alt) SwapTo(0x38, CMD);
            else { if (pressedKeys.ContainsKey(0x1D)) SwapTo(0x1D, CTRL); if (pressedKeys.ContainsKey(0x11D)) SwapTo(0x11D, CTRL_D); }
        }

        if (wentDown) { if (!pressedKeys.TryAdd(key, mac)) mac = pressedKeys[key]; }
        else if (pressedKeys.Remove(key, out var before)) mac = before;
        else return CallNextHookEx(hook, n, w, l); // it was pressed before the screen got the focus
        if (wentDown && Types(key) && Letter(k.vk, k.scan) is { } letter)
        {
            if (letter != "") { accent = ""; write(mac, letter); }
            else { accent = output[0].ToString(); accentKey = mac; }
            return 1;
        }
        // Enter, Tab or arrow after an accent on its own (' ~ ^): Windows types the accent, and it must come out here too.
        if (wentDown && accent != "" && !IsModifier(key))
        {
            ToUnicodeEx(0x20, 0x39, new byte[256], output, output.Length, 0, GetKeyboardLayout(0)); // empties the accent stored in Windows
            if (key is not (0x0E or 0x01)) { write(accentKey, accent); send(accentKey, false); }
            accent = "";
            if (key == 0x0E) { pressedKeys.Remove(key); return 1; } // Backspace only undoes the accent
        }
        send(mac, wentDown);
        return 1;
    }

    void PassModifiers()
    {
        foreach (var (t, vk) in new[] { (0x1D, 0xA2), (0x11D, 0xA3), (0x38, 0xA4), (0x2A, 0xA0), (0x36, 0xA1) })
            if (pressedKeys.Remove(t, out var c)) { send(c, false); OnWindows((byte)vk, (byte)t, t > 0xFF ? 1u : 0); }
    }

    static bool Types(int t) => t is >= 0x02 and <= 0x0D or >= 0x10 and <= 0x1B or >= 0x1E and <= 0x29 or >= 0x2B and <= 0x35 or 0x39 or 0x56 or 0x73;

    static bool IsModifier(int t) => t is 0x1D or 0x11D or 0x2A or 0x36 or 0x38 or 0x138 or 0x3A or 0x15B or 0x15C;

    readonly HashSet<(uint, int, uint)> seenIds = new();
    string accent = ""; // accent waiting for the next letter
    ushort accentKey;
    readonly byte[] state = new byte[256];
    readonly char[] output = new char[8];

    /// null = there is no letter (the position goes); empty = accent waiting for the next key.
    string? Letter(uint vk, uint scan)
    {
        if (pressedKeys.ContainsKey(0x38)) return null; // left Alt is the Mac's Option
        bool shortcut = pressedKeys.ContainsKey(0x1D) || pressedKeys.ContainsKey(0x11D) || pressedKeys.ContainsKey(0x15B) || pressedKeys.ContainsKey(0x15C);
        bool altgr = pressedKeys.ContainsKey(0x138);
        // Caps Lock is left to the Mac, which has its own state.
        state[0x10] = (byte)(pressedKeys.ContainsKey(0x2A) || pressedKeys.ContainsKey(0x36) ? 0x80 : 0);
        state[0x11] = state[0x12] = (byte)(altgr ? 0x80 : 0);
        // In the shortcut, 4 = do not touch the pending accent.
        int n = ToUnicodeEx(vk, scan, state, output, output.Length, shortcut ? 4u : 0u, GetKeyboardLayout(0));
        if (n < 0) return shortcut ? null : "";
        if (n == 0 || n > 4 || output.AsSpan(0, n).ContainsAnyInRange('\0', '\x1F')) return null;
        return new string(output, 0, n);
    }

    void SwapTo(int key, ushort dest)
    {
        var current = pressedKeys[key];
        if (current == dest) return;
        send(current, false);
        pressedKeys[key] = dest;
        send(dest, true);
    }

    public void Dispose() { Active = false; UnhookWindowsHookEx(hook); }

    delegate IntPtr Proc(int n, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] struct KBD { public uint vk, scan, flags, time; public IntPtr extra; }
    [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetWindowsHookEx(int id, Proc p, IntPtr m, uint t);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ToUnicodeEx(uint vk, uint scan, byte[] state, [Out] char[] output, int length, uint choices, IntPtr layout);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint kind);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint op, IntPtr extra);
    [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int n, IntPtr w, IntPtr l);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string? n);
}
