using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using Vortice;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;
using Vortice.MediaFoundation;

namespace CommandRemoteDesktop;

/// Decodes HEVC on the graphics card and draws in the window, all on its own thread.
sealed class Video : IDisposable
{
    readonly IntPtr window;
    readonly BlockingCollection<byte[]> queue = new();
    readonly Thread thread;
    volatile int width, height;      // the Mac's screen
    volatile int windowW, windowH;     // window area
    volatile bool quit;

    public Action? OnConsumed;         // a frame left the queue
    public Action? OnLost;           // needs a complete frame
    public Action<string>? OnFailure;
    public int ShownCount;
    public int Decoded;
    public int Setups;               // how many times the graphics card was set up
    volatile bool simulateLoss;
    /// Only for the test: as if the card had been reset.
    public void SimulateLoss() => simulateLoss = true;

    ID3D11Device dev = null!;
    ID3D11DeviceContext ctx = null!;
    ID3D11VideoDevice vdev = null!;
    ID3D11VideoContext1 vctx = null!;
    IDXGISwapChain1 swap = null!;
    IMFDXGIDeviceManager manager = null!;
    IMFTransform? mft;
    ID3D11VideoProcessorEnumerator? enumerator;
    ID3D11VideoProcessor? processor;
    (int, int, int, int) procPara;
    IMFSample? lastItem;
    int swapW, swapH, mftL, mftA;
    bool waitForKey = true;
    long lastDraw, longestGap, since = Environment.TickCount64;
    int sumShown, sumFrames, lateOnes;
    double spent;
    long clock;

    public Video(IntPtr window, int l, int a)
    {
        this.window = window;
        windowW = l; windowH = a;
        thread = new Thread(RunLoopMain) { IsBackground = true, Name = "video", Priority = ThreadPriority.AboveNormal };
        thread.Start();
    }

    public void ChangeScreen(int l, int a) { width = l; height = a; }
    public void ResizeWindow(int l, int a) { windowW = l; windowH = a; }
    public void Frame(byte[] d) { if (!quit) queue.Add(d); }

    /// Where the Mac's picture sits inside the window, keeping the proportion.
    public static Rectangle Area(int l, int a, int jl, int already)
    {
        if (l <= 0 || a <= 0) return new Rectangle(0, 0, Math.Max(jl, 1), Math.Max(already, 1));
        double e = Math.Min((double)jl / l, (double)already / a);
        if (e is > 1 and < 1.04) e = 1; // almost real size: better sharp, with a thin border
        int w = Math.Max(1, (int)Math.Round(l * e)), h = Math.Max(1, (int)Math.Round(a * e));
        return new Rectangle((jl - w) / 2, (already - h) / 2, w, h);
    }
    public Rectangle CurrentArea => Area(width, height, windowW, windowH);

    void RunLoopMain()
    {
        try
        {
            MediaFactory.MFStartup(true).CheckError();
            Prepare();
            int failures = 0;
            while (!quit)
            {
                try
                {
                    if (simulateLoss) { simulateLoss = false; throw new DeviceLost(); }
                    if (!queue.TryTake(out var d, 30))
                    {
                        if (lastItem != null && (swapW != windowW || swapH != windowH)) Render();
                        continue;
                    }
                    OnConsumed?.Invoke();
                    var t0 = System.Diagnostics.Stopwatch.GetTimestamp();
                    bool key = d[0] == 1;
                    if (waitForKey && !key) continue;
                    if (mft == null || mftL != width || mftA != height) CreateDecoder();
                    // Frames that arrive in pairs show one per monitor refresh, instead of one of them vanishing.
                    // If the queue does not clear by itself, skip one now and then so the delay does not build up.
                    int keeps = queue.Count;
                    lateOnes = keeps == 0 ? 0 : lateOnes + 1;
                    bool skip = keeps >= 2 || lateOnes > 20;
                    if (Decode(d) && !skip) Render();
                    if (skip) lateOnes = 0;
                    waitForKey = false;
                    failures = 0;
                    spent += System.Diagnostics.Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
                    sumFrames++;
                    Summarize();
                }
                catch (Exception e) when (++failures < 5)
                {
                    Log.Write("video: " + e.Message);
                    // Driver updated or hung, or card swapped: the whole device dies, and a new decoder on it would fail too.
                    if (e is DeviceLost || dev.DeviceRemovedReason.Failure || failures >= 3) Redo();
                    else { mft?.Dispose(); mft = null; }
                    waitForKey = true;
                    OnLost?.Invoke();
                }
            }
        }
        catch (Exception e) { Log.Write("video stopped: " + e); if (!quit) OnFailure?.Invoke(T("Video failed:") + " " + e.Message); }
        finally { ReleaseKey(); }
    }

    sealed class DeviceLost : Exception;

    /// Recreates everything on the card. While the driver returns, it may refuse for a few seconds.
    void Redo()
    {
        for (int tries = 0; !quit; tries++)
        {
            ReleaseKey();
            try { Prepare(); Log.Write($"graphics card rebuilt on attempt {tries + 1}"); return; }
            catch (Exception e) when (tries < 20)
            {
                Log.Write("graphics card not back yet: " + e.Message);
                // Frames keep arriving and are useless by now: without confirming them, the Mac would think the network froze.
                for (long until = Environment.TickCount64 + 500; !quit && Environment.TickCount64 < until;) if (queue.TryTake(out _, 50)) OnConsumed?.Invoke();
            }
        }
    }

    void Summarize()
    {
        long now = Environment.TickCount64;
        if (now - since < 5000) return;
        if (sumFrames > 30) Log.Write($"5s: frames={sumFrames} shown={ShownCount - sumShown} ms={spent / sumFrames:0.0} longestGap={longestGap}ms area={CurrentArea.Width}x{CurrentArea.Height}");
        since = now; sumFrames = 0; sumShown = ShownCount; spent = 0; longestGap = 0;
    }

    void Prepare()
    {
        D3D11.D3D11CreateDevice((IDXGIAdapter?)null, DriverType.Hardware, DeviceCreationFlags.VideoSupport | DeviceCreationFlags.BgraSupport,
            [FeatureLevel.Level_11_1, FeatureLevel.Level_11_0], out ID3D11Device? d, out ID3D11DeviceContext? c).CheckError();
        dev = d!; ctx = c!;
        using (var mt = dev.QueryInterface<ID3D11Multithread>()) mt.SetMultithreadProtected(true);
        vdev = dev.QueryInterface<ID3D11VideoDevice>();
        vctx = ctx.QueryInterface<ID3D11VideoContext1>();
        manager = MediaFactory.MFCreateDXGIDeviceManager();
        manager.ResetDevice(dev).CheckError();

        using var dx = dev.QueryInterface<IDXGIDevice1>();
        dx.MaximumFrameLatency = 1;
        using var gpu = dx.GetAdapter();
        using var factory = gpu.GetParent<IDXGIFactory2>();
        swapW = Math.Max(windowW, 8); swapH = Math.Max(windowH, 8);
        swap = factory.CreateSwapChainForHwnd(dev, window, new SwapChainDescription1
        {
            Width = (uint)swapW, Height = (uint)swapH, Format = Format.B8G8R8A8_UNorm, SampleDescription = new SampleDescription(1, 0),
            BufferUsage = Usage.RenderTargetOutput, BufferCount = 3, Scaling = Scaling.None, SwapEffect = SwapEffect.FlipDiscard, AlphaMode = AlphaMode.Ignore,
        });
        factory.MakeWindowAssociation(window, WindowAssociationFlags.IgnoreAll);
        Setups++;
        Log.Write("graphics card: " + gpu.Description.Description);
    }

    void CreateDecoder()
    {
        mft?.Dispose(); mft = null;
        var input = new RegisterTypeInfo { GuidMajorType = MediaTypeGuids.Video, GuidSubtype = VideoFormatGuids.Hevc };
        const uint SYNCHRONOUS = 1, SORT = 0x40;
        using var list = MediaFactory.MFTEnumEx(TransformCategoryGuids.VideoDecoder, SYNCHRONOUS | SORT, input, null);
        var active = list.FirstOrDefault() ?? throw new Exception(T("Windows is missing the HEVC decoder (install 'HEVC Video Extensions')."));
        var m = active.ActivateObject<IMFTransform>();
        using (var a = m.Attributes)
        {
            a.Set(new Guid("9c27891a-ed7a-40e1-88e8-b22727a024ee"), 1u); // MF_LOW_LATENCY
        }
        m.ProcessMessage(TMessageType.MessageSetD3DManager, (nuint)(nint)manager.NativePointer);
        mftL = width; mftA = height;
        using (var t = MediaFactory.MFCreateMediaType())
        {
            t.Set(MediaTypeAttributeKeys.MajorType, MediaTypeGuids.Video);
            t.Set(MediaTypeAttributeKeys.Subtype, VideoFormatGuids.Hevc);
            t.Set(MediaTypeAttributeKeys.FrameSize, ((ulong)(uint)mftL << 32) | (uint)mftA);
            t.Set(MediaTypeAttributeKeys.InterlaceMode, 2u);
            m.SetInputType(0, t, 0);
        }
        ChooseOutput(m);
        m.ProcessMessage(TMessageType.MessageNotifyBeginStreaming, 0);
        m.ProcessMessage(TMessageType.MessageNotifyStartOfStream, 0);
        mft = m;
        Log.Write($"decoder ready {mftL}x{mftA}");
    }

    static void ChooseOutput(IMFTransform m)
    {
        for (int i = 0; ; i++)
        {
            using var t = m.GetOutputAvailableType(0, i); // throws when they run out
            if (t.GetGUID(MediaTypeAttributeKeys.Subtype) != VideoFormatGuids.NV12) continue;
            m.SetOutputType(0, t, 0);
            return;
        }
    }

    unsafe bool Decode(byte[] d)
    {
        int n = d.Length - 1;
        using var buf = MediaFactory.MFCreateMemoryBuffer(n);
        buf.Lock(out IntPtr p, out _, out _);
        Marshal.Copy(d, 1, p, n);
        buf.Unlock();
        buf.CurrentLength = n;
        using var sample = MediaFactory.MFCreateSample();
        sample.AddBuffer(buf);
        sample.SampleTime = clock;
        clock += 166_667;
        mft!.ProcessInput(0, sample, 0);

        bool created = false;
        while (true)
        {
            var o = new OutputDataBuffer();
            var r = mft.ProcessOutput(ProcessOutputFlags.None, 1, ref o, out _);
            o.Events?.Dispose();
            if (r == Vortice.MediaFoundation.ResultCode.TransformNeedMoreInput) return created;
            if (r == Vortice.MediaFoundation.ResultCode.TransformStreamChange) { o.Sample?.Dispose(); ChooseOutput(mft); continue; }
            r.CheckError();
            if (o.Sample == null) return created;
            lastItem?.Dispose();
            lastItem = o.Sample;
            Decoded++;
            created = true;
        }
    }

    void Render()
    {
        if (lastItem == null || windowW < 8 || windowH < 8) return;
        if (swapW != windowW || swapH != windowH)
        {
            swapW = windowW; swapH = windowH;
            swap.ResizeBuffers(0, (uint)swapW, (uint)swapH, Format.Unknown, SwapChainFlags.None).CheckError();
        }
        PrepareProcessor();
        using var mb = lastItem.GetBufferByIndex(0);
        using var db = mb.QueryInterface<IMFDXGIBuffer>();
        using var tex = new ID3D11Texture2D(db.GetResource(typeof(ID3D11Texture2D).GUID));
        using var inp = vdev.CreateVideoProcessorInputView(tex, enumerator!, new VideoProcessorInputViewDescription
        {
            ViewDimension = VideoProcessorInputViewDimension.Texture2D,
            Texture2D = new Texture2DVideoProcessorInputView { MipSlice = 0, ArraySlice = db.SubresourceIndex },
        });
        using var backdrop = swap.GetBuffer<ID3D11Texture2D>(0);
        using var leaves = vdev.CreateVideoProcessorOutputView(backdrop, enumerator!, new VideoProcessorOutputViewDescription
        {
            ViewDimension = VideoProcessorOutputViewDimension.Texture2D,
        });
        vctx.VideoProcessorBlt(processor!, leaves, 0, 1, [new VideoProcessorStream { Enable = true, InputSurface = inp }]).CheckError();
        swap.Present(1, PresentFlags.None).CheckError();
        ShownCount++;
        long now = Environment.TickCount64;
        if (now - lastDraw < 200) longestGap = Math.Max(longestGap, now - lastDraw);
        lastDraw = now;
    }

    void PrepareProcessor()
    {
        var target = (mftL, mftA, swapW, swapH);
        if (processor != null && procPara == target) return;
        processor?.Dispose(); enumerator?.Dispose();
        enumerator = vdev.CreateVideoProcessorEnumerator(new VideoProcessorContentDescription
        {
            InputFrameFormat = VideoFrameFormat.Progressive, InputFrameRate = new Rational(60, 1), OutputFrameRate = new Rational(60, 1),
            InputWidth = (uint)mftL, InputHeight = (uint)mftA, OutputWidth = (uint)swapW, OutputHeight = (uint)swapH, Usage = VideoUsage.PlaybackNormal,
        });
        processor = vdev.CreateVideoProcessor(enumerator, 0);
        vctx.VideoProcessorSetStreamFrameFormat(processor, 0, VideoFrameFormat.Progressive);
        vctx.VideoProcessorSetStreamColorSpace1(processor, 0, ColorSpaceType.YcbcrStudioG22LeftP709);
        vctx.VideoProcessorSetOutputColorSpace1(processor, ColorSpaceType.RgbFullG22NoneP709);
        vctx.VideoProcessorSetStreamAutoProcessingMode(processor, 0, false);
        vctx.VideoProcessorSetStreamSourceRect(processor, 0, true, new RawRect(0, 0, mftL, mftA)); // crops the excess (1088 -> 1080)
        var r = Area(mftL, mftA, swapW, swapH);
        vctx.VideoProcessorSetStreamDestRect(processor, 0, true, new RawRect(r.Left, r.Top, r.Right, r.Bottom));
        procPara = target;
    }

    void ReleaseKey()
    {
        lastItem?.Dispose(); lastItem = null; mft?.Dispose(); mft = null;
        processor?.Dispose(); processor = null; enumerator?.Dispose(); enumerator = null;
        swap?.Dispose(); swap = null!; manager?.Dispose(); manager = null!;
        // The window only accepts another picture after the previous one was really released.
        if (ctx != null) { ctx.ClearState(); ctx.Flush(); }
        vctx?.Dispose(); vctx = null!; vdev?.Dispose(); vdev = null!; ctx?.Dispose(); ctx = null!; dev?.Dispose(); dev = null!;
    }

    public void Dispose() { quit = true; thread.Join(2000); }
}
