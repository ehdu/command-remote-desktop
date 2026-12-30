using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using IData = System.Runtime.InteropServices.ComTypes.IDataObject;

namespace CommandRemoteDesktop;

/// The files of a copy from the Mac, read in order and only when someone pastes. Nothing touches the disk before that.
/// The Mac sends everything in sequence; each chunk is confirmed only after it is read, so whoever pastes sets the pace.
sealed class MacStream(FileList list, Action<uint> ask, Action<uint> confirm, Action clear)
{
    public readonly FileList Files = list;
    readonly object guardLock = new();
    readonly Queue<byte[]> arrived = new();
    byte[]? current; int used;
    int item; long readImage;          // where the reading is
    bool request, cleaning, broken;
    long touched;

    /// A copy idle for a while was abandoned halfway and does not hold back the others.
    public bool Moving { get { lock (guardLock) return request && !broken && item < Files.items.Count && Environment.TickCount64 - touched < 5000; } }

    /// Called by the network. Says whether the chunk belonged here.
    public bool DidArrive(byte[] d)
    {
        lock (guardLock)
        {
            if (!request || cleaning || broken) return request;
            arrived.Enqueue(d); Monitor.PulseAll(guardLock);
            return true;
        }
    }
    /// The Mac refused the fake request that marks the end of what was still coming from the previous one: now it can ask again.
    public bool Cleaned()
    {
        lock (guardLock) { if (!cleaning) return false; cleaning = false; }
        ask(Files.id);
        return true;
    }
    public void Break() { lock (guardLock) { broken = true; arrived.Clear(); current = null; Monitor.PulseAll(guardLock); } }
    /// Whoever was pasting finished or cancelled.
    public void Abandon()
    {
        lock (guardLock) { if (!request || broken || item >= Files.items.Count) return; Reset(); request = false; dirty = true; }
        clear();
    }
    bool dirty; // there was a request already: the next one must wait for what is still on its way
    void Reset() { arrived.Clear(); current = null; used = 0; item = 0; readImage = 0; }

    void Skip() { while (item < Files.items.Count && (Files.items[item].folder || readImage >= Files.items[item].size)) { item++; readImage = 0; } }

    /// Reads from the chosen file, starting at the given position.
    public int Read(int which, long location, byte[] targetPath, int howMany)
    {
        long remainder = Files.items[which].size - location;
        if (remainder <= 0 || howMany <= 0) return 0;
        lock (guardLock)
        {
            if (broken) throw new IOException();
            touched = Environment.TickCount64;
            bool goBack = request && (item > which || item == which && readImage > location);
            if (location > 0 && (goBack || !request)) throw new IOException(); // only going back to the start of a file is allowed
            if (goBack) { Reset(); request = false; dirty = true; }
            if (!request)
            {
                request = true; Skip();
                if (dirty) { cleaning = true; clear(); ask(0); } else ask(Files.id);
            }
            // A file the person chose to skip: go past it.
            while (item < which) Consume(null, 0, (int)Math.Min(int.MaxValue, Files.items[item].size - readImage));
            int n = 0;
            while (n < howMany && n < remainder)
            {
                if (n > 0 && current == null && arrived.Count == 0) break; // hand over what is already here
                n += Consume(targetPath, n, (int)Math.Min(howMany - n, remainder - n));
            }
            return n;
        }
    }

    int Consume(byte[]? targetPath, int on, int max)
    {
        if (current == null)
        {
            long until = Environment.TickCount64 + 60_000; // macOS may be asking whether the app can read the folder
            while (arrived.Count == 0)
            {
                if (broken || Environment.TickCount64 > until) { broken = true; throw new IOException(); }
                Monitor.Wait(guardLock, 500);
            }
            current = arrived.Dequeue(); used = 4;
        }
        int n = Math.Min(max, current.Length - used);
        if (targetPath != null) Buffer.BlockCopy(current, used, targetPath, on, n);
        used += n; readImage += n; touched = Environment.TickCount64;
        if (used == current.Length) { current = null; confirm(Files.id); }
        if (readImage >= Files.items[item].size) Skip();
        return n;
    }
}

/// What sits on the clipboard in place of the files. Explorer asks for the list, shows its own copy window and reads each file.
sealed class MacCopy : IData, MacCopy.IAsync
{
    readonly MacStream stream;
    readonly Func<MacStream, bool> begin;
    readonly byte[] description;
    bool operating;

    static readonly short fDescription = (short)DataFormats.GetFormat("FileGroupDescriptorW").Id, fContent = (short)DataFormats.GetFormat("FileContents").Id, fEffect = (short)DataFormats.GetFormat("Preferred DropEffect").Id;

    /// The callback says whether this stream may use the connection now.
    public MacCopy(MacStream stream, Func<MacStream, bool> begin)
    {
        this.stream = stream; this.begin = begin;
        var m = new MemoryStream(); var w = new BinaryWriter(m);
        w.Write(stream.Files.items.Count);
        foreach (var (i, name) in stream.Files.items.Zip(FileTransfer.Names(stream.Files.items)))
        {
            if (name.Length > 259) throw new IOException(T("The path of one of the files is too long for Windows."));
            w.Write(0x80004044u);                    // Unicode, progress window, size and attributes
            w.Write(new byte[32]);                   // clsid, icon and position
            w.Write(i.folder ? 0x10u : 0x80u);
            w.Write(new byte[24]);                   // dates
            w.Write((uint)(i.size >> 32)); w.Write((uint)i.size);
            var t = new byte[520]; System.Text.Encoding.Unicode.GetBytes(name, t); w.Write(t);
        }
        description = m.ToArray();
    }

    const int WrongFormat = unchecked((int)0x80040064);

    static FORMATETC Fmt(short id, TYMED t) => new() { cfFormat = id, dwAspect = DVASPECT.DVASPECT_CONTENT, lindex = -1, tymed = t };
    static readonly FORMATETC[] formats = [Fmt(fDescription, TYMED.TYMED_HGLOBAL), Fmt(fContent, TYMED.TYMED_ISTREAM), Fmt(fEffect, TYMED.TYMED_HGLOBAL)];

    public int QueryGetData(ref FORMATETC f) { foreach (var x in formats) if (x.cfFormat == f.cfFormat && (x.tymed & f.tymed) != 0) return 0; return WrongFormat; }

    public void GetData(ref FORMATETC f, out STGMEDIUM m)
    {
        m = default;
        if (QueryGetData(ref f) != 0) throw new COMException(null, WrongFormat);
        if (f.cfFormat == fContent)
        {
            if (f.lindex < 0 || f.lindex >= stream.Files.items.Count) throw new COMException(null, unchecked((int)0x80040068));
            m.tymed = TYMED.TYMED_ISTREAM;
            m.unionmember = Marshal.GetComInterfaceForObject<Reading, IStream>(new Reading(stream, begin, f.lindex));
            return;
        }
        var d = f.cfFormat == fDescription ? description : [1, 0, 0, 0];
        m.tymed = TYMED.TYMED_HGLOBAL;
        m.unionmember = Marshal.AllocHGlobal(d.Length);
        Marshal.Copy(d, 0, m.unionmember, d.Length);
    }

    public IEnumFORMATETC EnumFormatEtc(DATADIR d)
    {
        if (d != DATADIR.DATADIR_GET) throw new NotImplementedException();
        Marshal.ThrowExceptionForHR(SHCreateStdEnumFmtEtc((uint)formats.Length, formats, out var e));
        return e;
    }
    public void GetDataHere(ref FORMATETC f, ref STGMEDIUM m) => throw new COMException(null, WrongFormat);
    public int GetCanonicalFormatEtc(ref FORMATETC a, out FORMATETC b) { b = a; b.ptd = 0; return 0x00040130; }
    public void SetData(ref FORMATETC f, ref STGMEDIUM m, bool releases) => throw new NotImplementedException(); // Explorer reports how it ended; not needed
    public int DAdvise(ref FORMATETC f, ADVF a, IAdviseSink s, out int c) { c = 0; return unchecked((int)0x80040003); }
    public void DUnadvise(int c) => throw new COMException(null, unchecked((int)0x80040003));
    public int EnumDAdvise(out IEnumSTATDATA? e) { e = null; return unchecked((int)0x80040003); }

    // With this, the window being pasted into does not freeze while the files arrive.
    public void SetAsyncMode(bool yes) { }
    public void GetAsyncMode(out bool yes) => yes = true;
    public void StartOperation(IBindCtx? c) => operating = true;
    public void InOperation(out bool yes) => yes = operating;
    public void EndOperation(int r, IBindCtx? c, uint effect) { operating = false; stream.Abandon(); }

    [ComImport, Guid("3D8B0590-F691-11d2-8EA9-006097DF5BD4"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAsync
    {
        void SetAsyncMode([MarshalAs(UnmanagedType.Bool)] bool yes);
        void GetAsyncMode([MarshalAs(UnmanagedType.Bool)] out bool yes);
        void StartOperation(IBindCtx? c);
        void InOperation([MarshalAs(UnmanagedType.Bool)] out bool yes);
        void EndOperation(int r, IBindCtx? c, uint effect);
    }

    [DllImport("shell32.dll")] static extern int SHCreateStdEnumFmtEtc(uint n, [MarshalAs(UnmanagedType.LPArray)] FORMATETC[] f, out IEnumFORMATETC e);

    sealed class Reading(MacStream stream, Func<MacStream, bool> begin, int which) : IStream
    {
        long location;
        public void Read(byte[] b, int n, nint readBytes)
        {
            int r;
            try { if (!begin(stream)) throw new IOException(); r = stream.Read(which, location, b, n); }
            catch (IOException) { throw new COMException(null, unchecked((int)0x8003001E)); } // read failure
            location += r;
            if (readBytes != 0) Marshal.WriteInt32(readBytes, r);
        }
        public void Seek(long d, int origin, nint fresh)
        {
            long p = origin switch { 0 => d, 1 => location + d, _ => stream.Files.items[which].size + d };
            if (p != location && p != 0) throw new COMException(null, unchecked((int)0x80030001));
            location = p;
            if (fresh != 0) Marshal.WriteInt64(fresh, p);
        }
        public void Stat(out STATSTG s, int f) => s = new STATSTG { type = 2, cbSize = stream.Files.items[which].size };
        public void CopyTo(IStream dest, long n, nint readBytes, nint written)
        {
            var b = new byte[131072]; long went = 0;
            while (went < n) { int r = stream.Read(which, location, b, (int)Math.Min(b.Length, n - went)); if (r == 0) break; dest.Write(b, r, 0); location += r; went += r; }
            if (readBytes != 0) Marshal.WriteInt64(readBytes, went);
            if (written != 0) Marshal.WriteInt64(written, went);
        }
        public void Write(byte[] b, int n, nint e) => throw new COMException(null, unchecked((int)0x80030005));
        public void SetSize(long n) => throw new COMException(null, unchecked((int)0x80030005));
        public void Clone(out IStream s) => throw new NotImplementedException();
        public void Commit(int f) { }
        public void Revert() { }
        public void LockRegion(long a, long b, int c) => throw new COMException(null, unchecked((int)0x80030001));
        public void UnlockRegion(long a, long b, int c) => throw new COMException(null, unchecked((int)0x80030001));
    }

    // ---- The clipboard. Whoever owns it answers whoever pastes, and that waits for the network: it has its own thread, so the window never stops.

    static readonly Lazy<Control> line = new(() =>
    {
        Control? c = null; using var ready = new ManualResetEventSlim();
        var t = new Thread(() => { Application.OleRequired(); c = new Control(); c.CreateControl(); _ = c.Handle; ready.Set(); Application.Run(); }) { IsBackground = true, Name = "copy" };
        t.SetApartmentState(ApartmentState.STA); t.Start(); ready.Wait();
        return c!;
    });
    static MacCopy? placed;

    /// Returns the copy's number, or 0 if another program was using the clipboard.
    public static uint Place(MacCopy c) => line.Value.Invoke(() =>
    {
        for (int i = 0; i < 10; i++) { if (OleSetClipboard(c) == 0) { placed = c; return GetClipboardSequenceNumber(); } Thread.Sleep(20); }
        return 0u;
    });
    /// The connection ended: the files can no longer come. Leaves it alone if something else was copied.
    public static void Take()
    {
        if (line.IsValueCreated) line.Value.BeginInvoke(() => { if (placed != null && OleIsCurrentClipboard(placed) == 0) OleSetClipboard(null); placed = null; });
    }

    [DllImport("ole32.dll")] static extern int OleSetClipboard(IData? d);
    [DllImport("ole32.dll")] static extern int OleIsCurrentClipboard(IData d);
    [DllImport("user32.dll")] static extern uint GetClipboardSequenceNumber();
}
