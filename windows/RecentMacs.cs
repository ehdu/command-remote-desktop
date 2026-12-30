using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

/// The Macs in the taskbar icon's menu (right button), as Remote Desktop Connection does.
static class RecentMacs
{
    public const string Command = "--conectar";
    const string Mark = "CommandRemote.Mac.";

    /// Rebuilds the list. Returns the addresses the person removed from it through Windows itself, which must not come back on their own.
    public static List<string> Sync(IEnumerable<SavedMac> macs)
    {
        var removedOnes = new List<string>();
        try
        {
            var list = (ICustomDestinationList)new DestinationList();
            var iCollection = typeof(IObjectArray).GUID;
            list.BeginList(out _, ref iCollection, out var outside);
            outside.GetCount(out var n);
            for (uint i = 0; i < n; i++)
            {
                var iLink = typeof(IShellLinkW).GUID;
                try { outside.GetAt(i, ref iLink, out var o); var t = new char[1024]; ((IShellLinkW)o).GetArguments(t, t.Length); if (Address(new string(t).TrimEnd('\0')) is { } e) removedOnes.Add(e); }
                catch (Exception e) when (e is COMException or InvalidCastException) { }
            }
            var items = (IObjectCollection)new ObjectCollection();
            uint howMany = 0;
            foreach (var m in macs.Where(m => m.Address != "" && !m.Address.Contains('"') && !m.HiddenFromRecents && !removedOnes.Contains(m.Address, StringComparer.OrdinalIgnoreCase)).Take(10)) { items.AddObject(Link(m)); howMany++; }
            if (howMany > 0) list.AppendCategory(T("Recent"), (IObjectArray)items);
            list.CommitList();
        }
        // List turned off in the Windows Settings, for example: the app goes on without it.
        catch (Exception e) when (e is COMException or UnauthorizedAccessException or InvalidCastException or ArgumentException) { Log.Write("recents: " + e.Message); }
        return removedOnes;
    }

    static string? Address(string launchArguments) => launchArguments.StartsWith(Command + " \"") && launchArguments.EndsWith('"') ? launchArguments[(Command.Length + 2)..^1] : null;

    static object Link(SavedMac m)
    {
        var l = (IShellLinkW)new ShellLink();
        l.SetPath(Environment.ProcessPath!);
        l.SetArguments($"{Command} \"{m.Address}\"");
        l.SetIconLocation(Environment.ProcessPath!, 0);
        var p = (IPropertyStore)l;
        var key = new Switch { group = new("F29F85E0-4FF9-1068-AB91-08002B27B3D9"), id = 2 }; // the title
        var val = new Val { kind = 31, text = Marshal.StringToCoTaskMemUni(m.InList()) };
        try { p.SetValue(ref key, ref val); p.Commit(); } finally { Marshal.FreeCoTaskMem(val.text); }
        return l;
    }

    // ---- A Mac already open: bring its window forward, because a second connection would drop the first.

    /// By address and by identity: the same Mac can have two addresses, the home one and the Tailscale one.
    public static void SetMark(Form window, string address) => SetProp(window.Handle, Mark + address.ToLowerInvariant(), 1);

    public static bool BringForward(string address)
    {
        IntPtr didFind = 0;
        EnumWindows((h, _) => { if (GetProp(h, Mark + address.ToLowerInvariant()) == 0 || !IsWindowVisible(h)) return true; didFind = h; return false; }, 0);
        if (didFind == 0) return false;
        if (IsIconic(didFind)) ShowWindow(didFind, 9);
        SetForegroundWindow(didFind);
        return true;
    }

    delegate bool EnumCallback(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumCallback c, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SetProp(IntPtr h, string name, IntPtr v);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetProp(IntPtr h, string name);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int how);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);

    [StructLayout(LayoutKind.Sequential, Pack = 4)] struct Switch { public Guid group; public uint id; }
    [StructLayout(LayoutKind.Sequential)] struct Val { public ushort kind, a, b, c; public IntPtr text, resto; }

    [ComImport, Guid("77F10CF0-3DB5-4966-B520-B7C54FD35ED6")] class DestinationList;
    [ComImport, Guid("2D3468C1-36A7-43B6-AC24-D3F02FD9607A")] class ObjectCollection;
    [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class ShellLink;

    [ComImport, Guid("6332DEBF-87B5-4670-90C0-5E57B408A49E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ICustomDestinationList
    {
        void SetAppID([MarshalAs(UnmanagedType.LPWStr)] string id);
        void BeginList(out uint fitting, ref Guid kind, out IObjectArray removedOnes);
        void AppendCategory([MarshalAs(UnmanagedType.LPWStr)] string name, IObjectArray items);
        void AppendKnownCategory(int which);
        void AddUserTasks(IObjectArray items);
        void CommitList();
    }
    [ComImport, Guid("92CA9DCD-5622-4BBA-A805-5E9F541BD8C9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IObjectArray
    {
        void GetCount(out uint n);
        void GetAt(uint i, ref Guid kind, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    }
    [ComImport, Guid("5632B1A4-E38A-400A-928A-D4CD63230295"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IObjectCollection
    {
        void GetCount(out uint n);
        void GetAt(uint i, ref Guid kind, [MarshalAs(UnmanagedType.IUnknown)] out object o);
        void AddObject([MarshalAs(UnmanagedType.IUnknown)] object o);
    }
    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPropertyStore
    {
        void GetCount(out uint n);
        void GetAt(uint i, out Switch c);
        void GetValue(ref Switch c, out Val v);
        void SetValue(ref Switch c, ref Val v);
        void Commit();
    }
    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellLinkW
    {
        void GetPath(IntPtr t, int n, IntPtr payload, uint how);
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
        void Resolve(IntPtr h, uint how);
        void SetPath([MarshalAs(UnmanagedType.LPWStr)] string t);
    }
}
